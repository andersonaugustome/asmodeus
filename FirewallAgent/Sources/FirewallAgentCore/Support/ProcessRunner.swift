import Foundation

struct ProcessResult: Sendable {
    var status: Int32
    var stdout: String
    var stderr: String
}

enum ProcessRunnerError: Error, CustomStringConvertible {
    case executableMissing(String)
    case timedOut(String)
    case failed(String, Int32, String)

    var description: String {
        switch self {
        case .executableMissing(let path):
            return "Executável não encontrado: \(path)"
        case .timedOut(let path):
            return "Tempo esgotado ao executar \(path)"
        case .failed(let path, let status, let stderr):
            return "\(path) falhou (\(status)): \(stderr)"
        }
    }
}

enum ProcessRunner {
    static func run(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        stdin: Data? = nil,
        timeout: TimeInterval = 20
    ) async throws -> ProcessResult {
        try await Task.detached(priority: .utility) {
            try runSync(
                executable: executable,
                arguments: arguments,
                environment: environment,
                stdin: stdin,
                timeout: timeout
            )
        }.value
    }

    private static func runSync(
        executable: String,
        arguments: [String],
        environment: [String: String]?,
        stdin: Data?,
        timeout: TimeInterval
    ) throws -> ProcessResult {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw ProcessRunnerError.executableMissing(executable)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            var merged = ProcessInfo.processInfo.environment
            for (key, value) in environment {
                merged[key] = value
            }
            process.environment = merged
        }
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        if let stdin {
            let pipe = Pipe()
            process.standardInput = pipe
            try process.run()
            pipe.fileHandleForWriting.write(stdin)
            try pipe.fileHandleForWriting.close()
        } else {
            process.standardInput = FileHandle.nullDevice
            try process.run()
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            throw ProcessRunnerError.timedOut(executable)
        }
        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        return ProcessResult(
            status: process.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self)
        )
    }
}
