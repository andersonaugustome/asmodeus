import FirewallAgentCore
import Foundation

do {
    try await FirewallAgentMain.run()
} catch {
    FileHandle.standardError.write(Data("firewall-agent: \(error)\n".utf8))
    exit(1)
}
