import Foundation
import SharedModels

final class HostMonitor: @unchecked Sendable {
    private var previousCPU: CPUSample?

    func sample() -> HostResources? {
        guard let memory = memorySample() else { return nil }
        if previousCPU == nil {
            previousCPU = cpuSample()
            Thread.sleep(forTimeInterval: 0.15)
        }
        let cpu = cpuPercent() ?? 0
        let used = memory.total > memory.available ? memory.total - memory.available : 0
        let percent = memory.total == 0 ? 0 : (Double(used) / Double(memory.total)) * 100
        return HostResources(
            cpuPercent: cpu,
            memoryUsedBytes: used,
            memoryTotalBytes: memory.total,
            memoryPercent: percent
        )
    }

    private func cpuPercent() -> Double? {
        guard let current = cpuSample() else { return nil }
        defer { previousCPU = current }
        guard let previousCPU else { return nil }
        let totalDelta = current.total &- previousCPU.total
        let idleDelta = current.idle &- previousCPU.idle
        guard totalDelta > 0 else { return 0 }
        let busy = totalDelta > idleDelta ? totalDelta - idleDelta : 0
        return min(100, (Double(busy) / Double(totalDelta)) * 100)
    }

    private func cpuSample() -> CPUSample? {
        #if os(Linux)
        guard let text = try? String(contentsOfFile: "/proc/stat", encoding: .utf8) else { return nil }
        return Self.parseCPU(text)
        #else
        return nil
        #endif
    }

    private func memorySample() -> (total: UInt64, available: UInt64)? {
        #if os(Linux)
        guard let text = try? String(contentsOfFile: "/proc/meminfo", encoding: .utf8) else { return nil }
        return Self.parseMemory(text)
        #else
        return nil
        #endif
    }

    static func parseCPU(_ text: String) -> CPUSample? {
        guard let line = text.split(separator: "\n").first, line.hasPrefix("cpu ") else { return nil }
        let values = line.split(separator: " ").dropFirst().compactMap { UInt64($0) }
        guard values.count >= 4 else { return nil }
        let idle = values[3] + (values.count > 4 ? values[4] : 0)
        let total = values.reduce(0, +)
        return CPUSample(idle: idle, total: total)
    }

    static func parseMemory(_ text: String) -> (total: UInt64, available: UInt64)? {
        var total: UInt64?
        var available: UInt64?
        var free: UInt64?
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count >= 2, let value = UInt64(parts[1]) else { continue }
            let bytes = value * 1024
            switch parts[0] {
            case "MemTotal:": total = bytes
            case "MemAvailable:": available = bytes
            case "MemFree:": free = bytes
            default: break
            }
        }
        guard let total else { return nil }
        return (total, available ?? free ?? 0)
    }

    struct CPUSample: Equatable {
        var idle: UInt64
        var total: UInt64
    }
}
