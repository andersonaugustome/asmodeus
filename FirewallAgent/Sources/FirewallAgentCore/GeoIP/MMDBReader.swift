import Foundation

enum MMDBError: Error, CustomStringConvertible {
    case invalid(String)

    var description: String {
        switch self {
        case .invalid(let message): message
        }
    }
}

enum MMDBValue: Sendable {
    case string(String)
    case double(Double)
    case uint(UInt64)
    case int(Int64)
    case bool(Bool)
    case array([MMDBValue])
    case map([String: MMDBValue])
    case bytes(Data)
    case null

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var doubleValue: Double? {
        switch self {
        case .double(let value): value
        case .uint(let value): Double(value)
        case .int(let value): Double(value)
        default: nil
        }
    }

    var uintValue: UInt64? {
        switch self {
        case .uint(let value): value
        case .int(let value) where value >= 0: UInt64(value)
        default: nil
        }
    }

    subscript(key: String) -> MMDBValue? {
        if case .map(let map) = self { return map[key] }
        return nil
    }

    func path(_ keys: [String]) -> MMDBValue? {
        var current: MMDBValue? = self
        for key in keys {
            current = current?[key]
        }
        return current
    }
}

struct MMDBDatabase: Sendable {
    private let data: Data
    private let nodeCount: Int
    private let recordSize: Int
    private let ipVersion: Int
    private let searchTreeSize: Int
    private let dataSectionStart: Int
    private let metadataStart: Int

    init(contentsOf path: String) throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: path), options: [.mappedIfSafe])
        self.data = data
        let marker = Data([0xAB, 0xCD, 0xEF]) + Data("MaxMind.com".utf8)
        guard let markerRange = data.range(of: marker, options: .backwards) else {
            throw MMDBError.invalid("Marcador de metadata MMDB ausente")
        }
        let metadataStart = markerRange.upperBound
        self.metadataStart = metadataStart
        var cursor = metadataStart
        let metadata = try Self.decode(data: data, cursor: &cursor, base: metadataStart, depth: 0, budget: DecodeBudget())
        guard let nodeCount = metadata["node_count"]?.uintValue,
              let recordSize = metadata["record_size"]?.uintValue,
              let ipVersion = metadata["ip_version"]?.uintValue else {
            throw MMDBError.invalid("Metadata MMDB incompleta")
        }
        guard [24, 28, 32].contains(Int(recordSize)) else {
            throw MMDBError.invalid("record_size MMDB não suportado")
        }
        self.nodeCount = Int(nodeCount)
        self.recordSize = Int(recordSize)
        self.ipVersion = Int(ipVersion)
        let nodeBytes = (self.recordSize * 2) / 8
        self.searchTreeSize = self.nodeCount * nodeBytes
        self.dataSectionStart = self.searchTreeSize + 16
        guard self.dataSectionStart < markerRange.lowerBound else {
            throw MMDBError.invalid("Layout MMDB inconsistente")
        }
    }

    func lookup(_ ip: String) throws -> MMDBValue? {
        guard let raw = IPAddress.bytes(of: ip) else { return nil }
        var bits: [UInt8] = []
        if raw.count == 4 {
            if ipVersion == 6 {
                bits.append(contentsOf: Array(repeating: 0, count: 96))
            }
            bits.append(contentsOf: Self.bits(of: raw))
        } else if raw.count == 16 {
            guard ipVersion == 6 else { return nil }
            bits = Self.bits(of: raw)
        } else {
            return nil
        }

        var node = 0
        for bit in bits {
            if node >= nodeCount { break }
            let record = try readRecord(node: node, right: bit == 1)
            if record == nodeCount {
                return nil
            }
            if record < nodeCount {
                node = record
                continue
            }
            let offset = record - nodeCount
            guard offset >= 16 else { throw MMDBError.invalid("Ponteiro MMDB inválido") }
            var cursor = searchTreeSize + offset
            return try Self.decode(data: data, cursor: &cursor, base: dataSectionStart, depth: 0, budget: DecodeBudget())
        }
        return nil
    }

    private func readRecord(node: Int, right: Bool) throws -> Int {
        let nodeBytes = (recordSize * 2) / 8
        let offset = node * nodeBytes
        guard offset + nodeBytes <= searchTreeSize else {
            throw MMDBError.invalid("Nó MMDB fora do arquivo")
        }
        switch recordSize {
        case 24:
            let start = right ? offset + 3 : offset
            return Int(data[start]) << 16 | Int(data[start + 1]) << 8 | Int(data[start + 2])
        case 28:
            if right {
                let high = Int(data[offset + 3] & 0x0F)
                return high << 24 | Int(data[offset + 4]) << 16 | Int(data[offset + 5]) << 8 | Int(data[offset + 6])
            } else {
                let high = Int(data[offset + 3] >> 4)
                return high << 24 | Int(data[offset]) << 16 | Int(data[offset + 1]) << 8 | Int(data[offset + 2])
            }
        case 32:
            let start = right ? offset + 4 : offset
            return Int(data[start]) << 24 | Int(data[start + 1]) << 16 | Int(data[start + 2]) << 8 | Int(data[start + 3])
        default:
            throw MMDBError.invalid("record_size inválido")
        }
    }

    private static func bits(of bytes: [UInt8]) -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count * 8)
        for byte in bytes {
            for shift in stride(from: 7, through: 0, by: -1) {
                result.append((byte >> shift) & 1)
            }
        }
        return result
    }

    private final class DecodeBudget {
        var values = 0
        let maxValues = 4_096
        let maxDepth = 32
    }

    private static func decode(
        data: Data,
        cursor: inout Int,
        base: Int,
        depth: Int,
        budget: DecodeBudget
    ) throws -> MMDBValue {
        guard depth <= budget.maxDepth else { throw MMDBError.invalid("Profundidade MMDB excedida") }
        budget.values += 1
        guard budget.values <= budget.maxValues else { throw MMDBError.invalid("Orçamento de decodificação MMDB excedido") }
        guard cursor < data.count else { throw MMDBError.invalid("Leitura MMDB além do arquivo") }

        let control = data[cursor]
        cursor += 1
        var type = Int(control >> 5)
        if type == 0 {
            guard cursor < data.count else { throw MMDBError.invalid("Tipo estendido MMDB truncado") }
            type = Int(data[cursor]) + 7
            cursor += 1
        }

        if type == 1 {
            let pointer = try readPointer(control: control, data: data, cursor: &cursor)
            var target = base + pointer
            let decoded = try decode(data: data, cursor: &target, base: base, depth: depth + 1, budget: budget)
            return decoded
        }

        let size = try payloadSize(control: control, data: data, cursor: &cursor)
        switch type {
        case 2:
            let bytes = try readBytes(data: data, cursor: &cursor, count: size)
            guard let string = String(data: bytes, encoding: .utf8) else {
                throw MMDBError.invalid("String MMDB inválida")
            }
            return .string(string)
        case 3:
            let bytes = try readBytes(data: data, cursor: &cursor, count: size)
            guard bytes.count == 8 else { throw MMDBError.invalid("Double MMDB com tamanho inválido") }
            let bitPattern = bytes.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            return .double(Double(bitPattern: bitPattern))
        case 4:
            return .bytes(try readBytes(data: data, cursor: &cursor, count: size))
        case 5, 6, 9, 10:
            let value = try readUnsigned(data: data, cursor: &cursor, count: size)
            return .uint(value)
        case 7:
            var map: [String: MMDBValue] = [:]
            map.reserveCapacity(size)
            for _ in 0..<size {
                let keyValue = try decode(data: data, cursor: &cursor, base: base, depth: depth + 1, budget: budget)
                guard let key = keyValue.stringValue else { throw MMDBError.invalid("Chave MMDB inválida") }
                let value = try decode(data: data, cursor: &cursor, base: base, depth: depth + 1, budget: budget)
                map[key] = value
            }
            return .map(map)
        case 8:
            let value = try readUnsigned(data: data, cursor: &cursor, count: size)
            return .int(Int64(bitPattern: value))
        case 11:
            var array: [MMDBValue] = []
            array.reserveCapacity(min(size, 256))
            for _ in 0..<size {
                array.append(try decode(data: data, cursor: &cursor, base: base, depth: depth + 1, budget: budget))
            }
            return .array(array)
        case 14:
            return .bool(size != 0)
        case 15:
            let bytes = try readBytes(data: data, cursor: &cursor, count: size)
            guard bytes.count == 4 else { throw MMDBError.invalid("Float MMDB com tamanho inválido") }
            let bitPattern = bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            return .double(Double(Float(bitPattern: bitPattern)))
        default:
            _ = try readBytes(data: data, cursor: &cursor, count: size)
            return .null
        }
    }

    private static func payloadSize(control: UInt8, data: Data, cursor: inout Int) throws -> Int {
        let raw = Int(control & 0x1F)
        switch raw {
        case 0..<29:
            return raw
        case 29:
            let next = try readBytes(data: data, cursor: &cursor, count: 1)
            return 29 + Int(next[0])
        case 30:
            let next = try readBytes(data: data, cursor: &cursor, count: 2)
            return 285 + (Int(next[0]) << 8 | Int(next[1]))
        default:
            let next = try readBytes(data: data, cursor: &cursor, count: 3)
            return 65_821 + (Int(next[0]) << 16 | Int(next[1]) << 8 | Int(next[2]))
        }
    }

    private static func readPointer(control: UInt8, data: Data, cursor: inout Int) throws -> Int {
        let size = Int((control >> 3) & 0x03)
        let valueBits = Int(control & 0x07)
        switch size {
        case 0:
            let next = try readBytes(data: data, cursor: &cursor, count: 1)
            return (valueBits << 8) | Int(next[0])
        case 1:
            let next = try readBytes(data: data, cursor: &cursor, count: 2)
            return ((valueBits << 16) | (Int(next[0]) << 8) | Int(next[1])) + 2048
        case 2:
            let next = try readBytes(data: data, cursor: &cursor, count: 3)
            return ((valueBits << 24) | (Int(next[0]) << 16) | (Int(next[1]) << 8) | Int(next[2])) + 526_336
        default:
            let next = try readBytes(data: data, cursor: &cursor, count: 4)
            return Int(next[0]) << 24 | Int(next[1]) << 16 | Int(next[2]) << 8 | Int(next[3])
        }
    }

    private static func readUnsigned(data: Data, cursor: inout Int, count: Int) throws -> UInt64 {
        guard count <= 8 else { throw MMDBError.invalid("Inteiro MMDB longo demais") }
        let bytes = try readBytes(data: data, cursor: &cursor, count: count)
        return bytes.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }

    private static func readBytes(data: Data, cursor: inout Int, count: Int) throws -> Data {
        guard count >= 0, cursor + count <= data.count else {
            throw MMDBError.invalid("Campo MMDB truncado")
        }
        let slice = data.subdata(in: cursor..<(cursor + count))
        cursor += count
        return slice
    }
}
