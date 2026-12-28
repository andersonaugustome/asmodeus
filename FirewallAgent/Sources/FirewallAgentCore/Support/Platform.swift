import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

enum Platform {
    static var hostname: String {
        var buffer = [CChar](repeating: 0, count: 256)
        let result = buffer.withUnsafeMutableBufferPointer { pointer -> Int32 in
            guard let base = pointer.baseAddress else { return -1 }
            return gethostname(base, pointer.count)
        }
        guard result == 0 else { return "unknown" }
        return String(cString: buffer)
    }

    static func fileIdentity(path: String) -> (inode: UInt64, size: UInt64)? {
        var info = stat()
        let status = path.withCString { stat($0, &info) }
        guard status == 0 else { return nil }
        return (UInt64(info.st_ino), UInt64(info.st_size))
    }

    static func which(_ names: [String]) -> String? {
        for name in names where FileManager.default.isExecutableFile(atPath: name) {
            return name
        }
        return nil
    }
}

enum IPAddress {
    static func family(of value: String) -> Int32? {
        var ipv4 = in_addr()
        if value.withCString({ inet_pton(AF_INET, $0, &ipv4) }) == 1 {
            return AF_INET
        }
        var ipv6 = in6_addr()
        if value.withCString({ inet_pton(AF_INET6, $0, &ipv6) }) == 1 {
            return AF_INET6
        }
        return nil
    }

    static func isValid(_ value: String) -> Bool {
        family(of: value) != nil
    }

    static func bytes(of value: String) -> [UInt8]? {
        if family(of: value) == AF_INET {
            var addr = in_addr()
            guard value.withCString({ inet_pton(AF_INET, $0, &addr) }) == 1 else { return nil }
            return withUnsafeBytes(of: &addr) { Array($0) }
        }
        if family(of: value) == AF_INET6 {
            var addr = in6_addr()
            guard value.withCString({ inet_pton(AF_INET6, $0, &addr) }) == 1 else { return nil }
            return withUnsafeBytes(of: &addr) { Array($0) }
        }
        return nil
    }

    static func normalizeCIDR(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if isValid(trimmed) {
            return family(of: trimmed) == AF_INET ? "\(trimmed)/32" : "\(trimmed)/128"
        }
        let parts = trimmed.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, let prefix = Int(parts[1]), isValid(parts[0]) else { return nil }
        let maxPrefix = family(of: parts[0]) == AF_INET ? 32 : 128
        guard (0...maxPrefix).contains(prefix) else { return nil }
        return "\(parts[0])/\(prefix)"
    }

    static func contains(cidr: String, ip: String) -> Bool {
        guard let normalized = normalizeCIDR(cidr),
              let ipBytes = bytes(of: ip) else { return false }
        let parts = normalized.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let networkBytes = bytes(of: parts[0]),
              let prefix = Int(parts[1]),
              networkBytes.count == ipBytes.count else { return false }
        let fullBytes = prefix / 8
        let remainingBits = prefix % 8
        if fullBytes > 0 && networkBytes.prefix(fullBytes) != ipBytes.prefix(fullBytes) {
            return false
        }
        if remainingBits == 0 { return true }
        let mask = UInt8(0xFF << (8 - remainingBits))
        return (networkBytes[fullBytes] & mask) == (ipBytes[fullBytes] & mask)
    }

    static func isLoopback(_ ip: String) -> Bool {
        contains(cidr: "127.0.0.0/8", ip: ip) || ip == "::1"
    }

    static func isPrivateOrLocal(_ ip: String) -> Bool {
        if isLoopback(ip) { return true }
        let ranges = ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "fc00::/7", "fe80::/10"]
        return ranges.contains { contains(cidr: $0, ip: ip) }
    }
}

enum ConstantTime {
    static func equals(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        let count = max(left.count, right.count)
        var diff = left.count ^ right.count
        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            diff |= Int(a ^ b)
        }
        return diff == 0
    }
}
