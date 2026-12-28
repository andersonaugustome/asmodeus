import Foundation
import SharedModels

actor GitFeedSynchronizer {
    private let checkoutPath: String
    private var running = false

    init(checkoutPath: String) {
        self.checkoutPath = checkoutPath
    }

    func synchronize(
        configuration: FeedConfiguration,
        token: String?
    ) async throws -> (commit: String, manifest: FeedManifest, signatures: [Signature]) {
        guard !running else { throw AgentError.feed("Sincronização já em andamento") }
        running = true
        defer { running = false }

        let url = configuration.repositoryURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isAllowedRepository(url) else {
            throw AgentError.feed("URL de repositório rejeitada")
        }
        guard configuration.branch.range(of: #"^[A-Za-z0-9._/-]+$"#, options: .regularExpression) != nil else {
            throw AgentError.feed("Branch inválida")
        }
        guard let git = Platform.which(["/usr/bin/git", "/usr/local/bin/git"]) else {
            throw AgentError.feed("git não encontrado")
        }

        let parent = URL(fileURLWithPath: checkoutPath).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = checkoutPath + ".staging"
        try? FileManager.default.removeItem(atPath: staging)

        var environment = [
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_CONFIG_NOSYSTEM": "1"
        ]
        if configuration.authMode == "ssh", let key = configuration.sshKeyPath, !key.isEmpty {
            guard key.hasPrefix("/"), !key.contains("..") else {
                throw AgentError.feed("Caminho de chave SSH do feed inválido")
            }
            environment["GIT_SSH_COMMAND"] = "/usr/bin/ssh -i \(shellEscape(key)) -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes"
        }
        if configuration.authMode == "token", let token, !token.isEmpty {
            environment["NS_FW_GIT_TOKEN"] = token
            let askPass = parent.appendingPathComponent("git-askpass.sh").path
            let script = """
            #!/bin/sh
            case "$1" in
              *Username*) echo "x-access-token" ;;
              *) echo "$NS_FW_GIT_TOKEN" ;;
            esac
            """
            try script.write(toFile: askPass, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: askPass)
            environment["GIT_ASKPASS"] = askPass
            environment["SSH_ASKPASS"] = askPass
        }

        if url.hasPrefix("/") {
            try FileManager.default.copyItem(atPath: url, toPath: staging)
        } else if FileManager.default.fileExists(atPath: checkoutPath + "/.git") {
            try FileManager.default.copyItem(atPath: checkoutPath, toPath: staging)
            let fetch = try await ProcessRunner.run(
                executable: git,
                arguments: ["-C", staging, "fetch", "--depth", "1", "origin", configuration.branch],
                environment: environment,
                timeout: 60
            )
            guard fetch.status == 0 else { throw AgentError.feed(redact(fetch.stderr, token: token)) }
            let reset = try await ProcessRunner.run(
                executable: git,
                arguments: ["-C", staging, "reset", "--hard", "FETCH_HEAD"],
                environment: environment,
                timeout: 30
            )
            guard reset.status == 0 else { throw AgentError.feed(redact(reset.stderr, token: token)) }
        } else {
            let clone = try await ProcessRunner.run(
                executable: git,
                arguments: ["clone", "--depth", "1", "--branch", configuration.branch, url, staging],
                environment: environment,
                timeout: 90
            )
            guard clone.status == 0 else { throw AgentError.feed(redact(clone.stderr, token: token)) }
        }

        let loaded = try FeedLoader.load(from: staging)
        let commit: String
        if FileManager.default.fileExists(atPath: staging + "/.git") {
            let rev = try await ProcessRunner.run(
                executable: git,
                arguments: ["-C", staging, "rev-parse", "HEAD"],
                timeout: 10
            )
            commit = rev.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            commit = "local"
        }

        let backup = checkoutPath + ".previous"
        try? FileManager.default.removeItem(atPath: backup)
        if FileManager.default.fileExists(atPath: checkoutPath) {
            try FileManager.default.moveItem(atPath: checkoutPath, toPath: backup)
        }
        do {
            try FileManager.default.moveItem(atPath: staging, toPath: checkoutPath)
            try? FileManager.default.removeItem(atPath: backup)
        } catch {
            if FileManager.default.fileExists(atPath: backup) {
                try? FileManager.default.moveItem(atPath: backup, toPath: checkoutPath)
            }
            throw error
        }
        return (commit, loaded.manifest, loaded.signatures)
    }

    private func isAllowedRepository(_ url: String) -> Bool {
        if url.hasPrefix("/") && !url.contains("..") { return true }
        if url.hasPrefix("https://") || url.hasPrefix("git@") || url.hasPrefix("ssh://") {
            return !url.contains(" ") && !url.contains(";") && !url.contains("|") && !url.contains("&")
        }
        return false
    }

    private func shellEscape(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func redact(_ text: String, token: String?) -> String {
        guard let token, !token.isEmpty else { return text }
        return text.replacingOccurrences(of: token, with: "***")
    }
}
