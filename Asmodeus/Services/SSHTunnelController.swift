import Darwin
import Foundation

@MainActor
final class SSHTunnelController: ObservableObject {
    @Published private(set) var state: TunnelState = .disconnected
    @Published private(set) var localPort: Int?

    private var process: Process?
    private var profile: ServerProfile?
    private var secret: String?
    private var shouldRun = false
    private var reconnectTask: Task<Void, Never>?
    private var askPassURL: URL?

    func connect(profile: ServerProfile, secret: String?) {
        self.profile = profile
        self.secret = secret
        shouldRun = true
        startProcess(reconnecting: false)
    }

    func disconnect() {
        shouldRun = false
        reconnectTask?.cancel()
        reconnectTask = nil
        process?.terminate()
        process = nil
        cleanupAskPass()
        localPort = nil
        state = .disconnected
    }

    private func startProcess(reconnecting: Bool) {
        guard let profile else { return }
        process?.terminate()
        state = reconnecting ? .reconnecting : .connecting
        do {
            let port = try Self.freeLocalPort()
            localPort = port
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
            process.arguments = sshArguments(profile: profile, localPort: port)
            var environment = ProcessInfo.processInfo.environment
            if usesAskPass {
                let askPass = try writeAskPass(secret: secret ?? "")
                environment["SSH_ASKPASS"] = askPass.path
                environment["SSH_ASKPASS_REQUIRE"] = "force"
                environment["DISPLAY"] = "localhost:0"
            }
            process.environment = environment
            let stderr = Pipe()
            process.standardError = stderr
            process.standardOutput = FileHandle.nullDevice
            process.terminationHandler = { [weak self] finished in
                let data = stderr.fileHandleForReading.readDataToEndOfFile()
                let message = String(decoding: data, as: UTF8.self)
                Task { @MainActor in
                    self?.handleTermination(status: finished.terminationStatus, message: message)
                }
            }
            try process.run()
            self.process = process
            Task { [weak self] in
                await self?.confirmIfAlive(port: port)
            }
        } catch {
            state = .failed(error.localizedDescription)
            scheduleReconnect()
        }
    }

    private func confirmIfAlive(port: Int) async {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/v1/health")!)
        request.timeoutInterval = 2
        for _ in 0..<16 {
            guard process?.isRunning == true else { return }
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                    state = .connected
                    return
                }
            } catch {
                // A autenticação por senha pode levar alguns segundos até o túnel aceitar conexões.
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        if process?.isRunning == true {
            state = .failed("Túnel SSH ativo, agente local indisponível")
        }
    }

    private func handleTermination(status: Int32, message: String) {
        cleanupAskPass()
        process = nil
        guard shouldRun else {
            state = .disconnected
            return
        }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        state = .failed(trimmed.isEmpty ? "SSH encerrou com status \(status)" : trimmed)
        if Self.isAuthenticationFailure(trimmed) {
            shouldRun = false
            return
        }
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        guard shouldRun else { return }
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.shouldRun, !Task.isCancelled else { return }
            self.startProcess(reconnecting: true)
        }
    }

    private var usesAskPass: Bool {
        guard let profile else { return false }
        switch profile.authMethod {
        case .password:
            return true
        case .key:
            return !(secret ?? "").isEmpty
        }
    }

    private func sshArguments(profile: ServerProfile, localPort: Int) -> [String] {
        var arguments = [
            "-N",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ServerAliveInterval=15",
            "-o", "ServerAliveCountMax=3",
            "-o", "StrictHostKeyChecking=yes",
            "-o", "NumberOfPasswordPrompts=1"
        ]
        switch profile.authMethod {
        case .key:
            arguments += [
                "-o", "IdentitiesOnly=yes",
                "-o", "BatchMode=\(usesAskPass ? "no" : "yes")",
                "-o", "PreferredAuthentications=publickey",
                "-i", profile.privateKeyPath
            ]
        case .password:
            arguments += [
                "-o", "BatchMode=no",
                "-o", "PubkeyAuthentication=no",
                "-o", "PreferredAuthentications=keyboard-interactive,password",
                "-o", "KbdInteractiveAuthentication=yes",
                "-o", "PasswordAuthentication=yes"
            ]
        }
        arguments += [
            "-p", String(profile.sshPort),
            "-L", "127.0.0.1:\(localPort):127.0.0.1:\(profile.remoteAgentPort)",
            "\(profile.username)@\(profile.host)"
        ]
        return arguments
    }

    private static func isAuthenticationFailure(_ message: String) -> Bool {
        let text = message.lowercased()
        return text.contains("permission denied")
            || text.contains("authentication failed")
            || text.contains("too many authentication failures")
    }

    private func writeAskPass(secret: String) throws -> URL {
        cleanupAskPass()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("asmodeus-askpass-\(UUID().uuidString).sh")
        let escaped = secret.replacingOccurrences(of: "'", with: "'\\''")
        let script = "#!/bin/sh\necho '\(escaped)'\n"
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        askPassURL = url
        return url
    }

    private func cleanupAskPass() {
        if let askPassURL {
            try? FileManager.default.removeItem(at: askPassURL)
        }
        askPassURL = nil
    }

    private static func freeLocalPort() throws -> Int {
        let socketFD = socket(AF_INET, SOCK_STREAM, 0)
        guard socketFD >= 0 else { throw TunnelError.portUnavailable }
        defer { close(socketFD) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(socketFD, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { throw TunnelError.portUnavailable }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(socketFD, sockaddrPointer, &length)
            }
        }
        guard nameResult == 0 else { throw TunnelError.portUnavailable }
        return Int(UInt16(bigEndian: address.sin_port))
    }
}

enum TunnelError: LocalizedError {
    case portUnavailable
    var errorDescription: String? { "Não foi possível reservar uma porta local para o túnel SSH" }
}
