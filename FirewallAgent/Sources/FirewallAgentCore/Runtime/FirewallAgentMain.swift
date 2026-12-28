import Foundation
import Logging
import SharedModels

public enum FirewallAgentMain {
    public static func run() async throws {
        let configPath = argumentValue("--config")
            ?? ProcessInfo.processInfo.environment["FIREWALL_AGENT_CONFIG"]
            ?? "/etc/firewall-agent/config.json"
        let configuration = try AgentConfiguration.load(from: configPath).validated()
        let database = try AgentDatabase(path: configuration.databasePath)
        let hub = EventHub()
        let runtime = AgentRuntime(configuration: configuration, database: database, hub: hub)
        try await runtime.bootstrap()

        let accessTailer = LogTailer(path: configuration.accessLogPath, database: database)
        let errorTailer = LogTailer(path: configuration.errorLogPath, database: database)
        let authTailer = LogTailer(path: configuration.resolvedAuthLogPath, database: database)
        await accessTailer.startFromPersistedOrEnd()
        await errorTailer.startFromPersistedOrEnd()
        await authTailer.startFromPersistedOrEnd()

        let logger = Logger(label: "firewall-agent")
        logger.info("firewall-agent online em \(configuration.bindHost):\(configuration.port) modo \(configuration.operatingMode.rawValue)")

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await APIServer.run(configuration: configuration, runtime: runtime, hub: hub)
            }
            group.addTask {
                while !Task.isCancelled {
                    let lines = await accessTailer.readNewLines()
                    for line in lines {
                        await runtime.handle(line: line, source: "access.log")
                    }
                    try await Task.sleep(for: .milliseconds(250))
                }
            }
            group.addTask {
                while !Task.isCancelled {
                    let lines = await errorTailer.readNewLines()
                    for line in lines {
                        await runtime.handle(line: line, source: "error.log")
                    }
                    try await Task.sleep(for: .milliseconds(500))
                }
            }
            group.addTask {
                while !Task.isCancelled {
                    let lines = await authTailer.readNewLines()
                    for line in lines {
                        await runtime.handle(line: line, source: "auth.log")
                    }
                    try await Task.sleep(for: .milliseconds(500))
                }
            }
            group.addTask {
                while !Task.isCancelled {
                    await runtime.expireBans()
                    let status = await runtime.status()
                    await hub.publish(StreamMessage(type: .status, status: status))
                    try await Task.sleep(for: .seconds(5))
                }
            }
            group.addTask {
                while !Task.isCancelled {
                    let status = await runtime.status()
                    let interval = max(60, status.settings.feedSyncIntervalSeconds)
                    try await Task.sleep(for: .seconds(interval))
                    let feed = await runtime.feedConfiguration()
                    if !feed.repositoryURL.isEmpty {
                        _ = try? await runtime.synchronizeFeed()
                    }
                }
            }
            try await group.next()
            group.cancelAll()
        }
    }

    private static func argumentValue(_ name: String) -> String? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: name), args.index(after: index) < args.endIndex else { return nil }
        return args[args.index(after: index)]
    }
}
