import Foundation

actor LogTailer {
    private let path: String
    private let database: AgentDatabase
    private var handle: FileHandle?
    private var inode: UInt64 = 0
    private var offset: UInt64 = 0
    private var pending = Data()

    init(path: String, database: AgentDatabase) {
        self.path = path
        self.database = database
    }

    func startFromPersistedOrEnd() async {
        if let saved = try? await database.cursor(for: path),
           let identity = Platform.fileIdentity(path: path),
           identity.inode == saved.inode,
           saved.offset <= identity.size {
            inode = saved.inode
            offset = saved.offset
        } else if let identity = Platform.fileIdentity(path: path) {
            inode = identity.inode
            offset = identity.size
        }
        openHandle(seekTo: offset)
    }

    func readNewLines() async -> [String] {
        reopenIfRotated()
        guard let handle else { return [] }
        do {
            try handle.seek(toOffset: offset)
            let chunk = try handle.read(upToCount: 64 * 1024) ?? Data()
            guard !chunk.isEmpty else { return [] }
            offset += UInt64(chunk.count)
            pending.append(chunk)
            var lines: [String] = []
            while let range = pending.range(of: Data([0x0A])) {
                let lineData = pending.subdata(in: pending.startIndex..<range.lowerBound)
                pending.removeSubrange(pending.startIndex...range.lowerBound)
                if var line = String(data: lineData, encoding: .utf8) {
                    if line.hasSuffix("\r") { line.removeLast() }
                    if !line.isEmpty { lines.append(line) }
                }
            }
            try? await database.saveCursor(path: path, inode: inode, offset: offset)
            return lines
        } catch {
            closeHandle()
            return []
        }
    }

    private func reopenIfRotated() {
        guard let identity = Platform.fileIdentity(path: path) else {
            closeHandle()
            return
        }
        if handle == nil {
            openHandle(seekTo: min(offset, identity.size))
            return
        }
        if identity.inode != inode || identity.size < offset {
            inode = identity.inode
            offset = 0
            pending.removeAll(keepingCapacity: true)
            openHandle(seekTo: 0)
        }
    }

    private func openHandle(seekTo offset: UInt64) {
        closeHandle()
        guard FileManager.default.fileExists(atPath: path) else { return }
        handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path))
        try? handle?.seek(toOffset: offset)
        self.offset = offset
        if let identity = Platform.fileIdentity(path: path) {
            inode = identity.inode
        }
    }

    private func closeHandle() {
        try? handle?.close()
        handle = nil
    }
}
