import Foundation
import GRDB
import SharedModels

actor AgentDatabase {
    private let queue: DatabaseQueue
    private let encoder = APIJSON.encoder()
    private let decoder = APIJSON.decoder()

    init(path: String) throws {
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            try db.execute(sql: "PRAGMA journal_mode = WAL")
        }
        let queue = try DatabaseQueue(path: path, configuration: configuration)
        self.queue = queue
        try Self.migrate(queue)
    }

    private static func migrate(_ queue: DatabaseQueue) throws {
        try queue.write { db in
            try db.execute(sql: """
            CREATE TABLE IF NOT EXISTS kv (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS rules (
                id TEXT PRIMARY KEY,
                json TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS signatures_feed (
                id TEXT PRIMARY KEY,
                json TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS signatures_local (
                id TEXT PRIMARY KEY,
                json TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS signature_overrides (
                id TEXT PRIMARY KEY,
                json TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS whitelist (
                id TEXT PRIMARY KEY,
                cidr TEXT NOT NULL UNIQUE,
                note TEXT NOT NULL,
                created_at REAL NOT NULL,
                system INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS allowed_countries (
                id TEXT PRIMARY KEY,
                country_code TEXT NOT NULL UNIQUE,
                note TEXT NOT NULL,
                created_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS bans (
                id TEXT PRIMARY KEY,
                ip TEXT NOT NULL,
                kind TEXT NOT NULL,
                reason TEXT NOT NULL,
                created_at REAL NOT NULL,
                expires_at REAL,
                source_rule_id TEXT,
                active INTEGER NOT NULL
            );
            CREATE INDEX IF NOT EXISTS bans_ip ON bans(ip, active);
            CREATE TABLE IF NOT EXISTS events (
                id TEXT PRIMARY KEY,
                timestamp REAL NOT NULL,
                kind TEXT NOT NULL,
                ip TEXT NOT NULL,
                json TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS events_time ON events(timestamp DESC);
            CREATE TABLE IF NOT EXISTS metric_buckets (
                minute INTEGER PRIMARY KEY,
                requests INTEGER NOT NULL,
                blocked INTEGER NOT NULL,
                alerts INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS metric_categories (
                minute INTEGER NOT NULL,
                category TEXT NOT NULL,
                count INTEGER NOT NULL,
                PRIMARY KEY (minute, category)
            );
            CREATE TABLE IF NOT EXISTS tail_cursors (
                path TEXT PRIMARY KEY,
                inode INTEGER NOT NULL,
                offset INTEGER NOT NULL
            );
            """)
        }
    }

    func string(for key: String) throws -> String? {
        try queue.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM kv WHERE key = ?", arguments: [key])
        }
    }

    func setString(_ value: String, for key: String) throws {
        try queue.write { db in
            try db.execute(
                sql: "INSERT INTO kv(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                arguments: [key, value]
            )
        }
    }

    func loadCodable<T: Decodable>(_ type: T.Type, key: String) throws -> T? {
        guard let raw = try string(for: key), let data = raw.data(using: .utf8) else { return nil }
        return try decoder.decode(type, from: data)
    }

    func saveCodable<T: Encodable>(_ value: T, key: String) throws {
        let data = try encoder.encode(value)
        guard let raw = String(data: data, encoding: .utf8) else { return }
        try setString(raw, for: key)
    }

    func rules() throws -> [DetectionRule] {
        try fetchJSON(DetectionRule.self, sql: "SELECT json FROM rules ORDER BY id")
    }

    func saveRule(_ rule: DetectionRule) throws {
        try upsertJSON(table: "rules", id: rule.id, value: rule)
    }

    func replaceFeedSignatures(_ signatures: [Signature]) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM signatures_feed")
            for signature in signatures {
                let json = try encode(signature)
                try db.execute(sql: "INSERT INTO signatures_feed(id, json) VALUES(?, ?)", arguments: [signature.id, json])
            }
        }
    }

    func feedSignatures() throws -> [Signature] {
        try fetchJSON(Signature.self, sql: "SELECT json FROM signatures_feed ORDER BY id")
    }

    func localSignatures() throws -> [Signature] {
        try fetchJSON(Signature.self, sql: "SELECT json FROM signatures_local ORDER BY id")
    }

    func saveLocalSignature(_ signature: Signature) throws {
        try upsertJSON(table: "signatures_local", id: signature.id, value: signature)
    }

    func deleteLocalSignature(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM signatures_local WHERE id = ?", arguments: [id])
        }
    }

    func overrides() throws -> [SignatureOverride] {
        try fetchJSON(SignatureOverride.self, sql: "SELECT json FROM signature_overrides ORDER BY id")
    }

    func saveOverride(_ override: SignatureOverride) throws {
        try upsertJSON(table: "signature_overrides", id: override.id, value: override)
    }

    func whitelist() throws -> [WhitelistEntry] {
        try queue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT id, cidr, note, created_at, system FROM whitelist ORDER BY system DESC, cidr")
            return rows.map { row in
                WhitelistEntry(
                    id: row["id"],
                    cidr: row["cidr"],
                    note: row["note"],
                    createdAt: Date(timeIntervalSince1970: row["created_at"]),
                    system: (row["system"] as Int) == 1
                )
            }
        }
    }

    func saveWhitelist(_ entry: WhitelistEntry) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                INSERT INTO whitelist(id, cidr, note, created_at, system)
                VALUES(?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET cidr = excluded.cidr, note = excluded.note
                """,
                arguments: [entry.id, entry.cidr, entry.note, entry.createdAt.timeIntervalSince1970, entry.system ? 1 : 0]
            )
        }
    }

    func deleteWhitelist(id: String) throws -> WhitelistEntry? {
        let entries = try whitelist()
        guard let entry = entries.first(where: { $0.id == id }) else { return nil }
        if entry.system {
            throw AgentError.rejected("Entradas de sistema da whitelist não podem ser removidas")
        }
        try queue.write { db in
            try db.execute(sql: "DELETE FROM whitelist WHERE id = ?", arguments: [id])
        }
        return entry
    }

    func allowedCountries() throws -> [CountryAllow] {
        try queue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT id, country_code, note, created_at FROM allowed_countries ORDER BY country_code")
            return rows.map { row in
                CountryAllow(
                    id: row["id"],
                    countryCode: row["country_code"],
                    note: row["note"],
                    createdAt: Date(timeIntervalSince1970: row["created_at"])
                )
            }
        }
    }

    func saveAllowedCountry(_ entry: CountryAllow) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                INSERT INTO allowed_countries(id, country_code, note, created_at)
                VALUES(?, ?, ?, ?)
                ON CONFLICT(country_code) DO UPDATE SET note = excluded.note
                """,
                arguments: [entry.id, entry.countryCode, entry.note, entry.createdAt.timeIntervalSince1970]
            )
        }
    }

    func deleteAllowedCountry(id: String) throws -> CountryAllow? {
        let entries = try allowedCountries()
        guard let entry = entries.first(where: { $0.id == id }) else { return nil }
        try queue.write { db in
            try db.execute(sql: "DELETE FROM allowed_countries WHERE id = ?", arguments: [id])
        }
        return entry
    }

    func bans(activeOnly: Bool) throws -> [BanRecord] {
        try queue.read { db in
            let sql = activeOnly
                ? "SELECT id, ip, kind, reason, created_at, expires_at, source_rule_id, active FROM bans WHERE active = 1 ORDER BY created_at DESC"
                : "SELECT id, ip, kind, reason, created_at, expires_at, source_rule_id, active FROM bans ORDER BY created_at DESC LIMIT 500"
            return try Row.fetchAll(db, sql: sql).map(Self.ban(from:))
        }
    }

    func saveBan(_ ban: BanRecord) throws {
        try queue.write { db in
            try db.execute(sql: "UPDATE bans SET active = 0 WHERE ip = ? AND active = 1", arguments: [ban.ip])
            try db.execute(
                sql: """
                INSERT INTO bans(id, ip, kind, reason, created_at, expires_at, source_rule_id, active)
                VALUES(?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    ban.id,
                    ban.ip,
                    ban.kind.rawValue,
                    ban.reason,
                    ban.createdAt.timeIntervalSince1970,
                    ban.expiresAt?.timeIntervalSince1970,
                    ban.sourceRuleID,
                    ban.active ? 1 : 0
                ]
            )
        }
    }

    func deactivateBan(id: String) throws -> BanRecord? {
        let current = try bans(activeOnly: false).first(where: { $0.id == id })
        guard var current else { return nil }
        current.active = false
        try queue.write { db in
            try db.execute(sql: "UPDATE bans SET active = 0 WHERE id = ?", arguments: [id])
        }
        return current
    }

    func deactivateExpiredBans(now: Date = Date()) throws -> [BanRecord] {
        let expired = try bans(activeOnly: true).filter { ban in
            guard let expires = ban.expiresAt else { return false }
            return expires <= now
        }
        for ban in expired {
            _ = try deactivateBan(id: ban.id)
        }
        return expired
    }

    func insertEvent(_ event: AccessEvent, retention: Int) throws {
        let json = try encode(event)
        try queue.write { db in
            try db.execute(
                sql: "INSERT INTO events(id, timestamp, kind, ip, json) VALUES(?, ?, ?, ?, ?)",
                arguments: [event.id, event.timestamp.timeIntervalSince1970, event.kind.rawValue, event.ip, json]
            )
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM events") ?? 0
            if count > retention {
                let overflow = count - retention
                try db.execute(
                    sql: "DELETE FROM events WHERE id IN (SELECT id FROM events ORDER BY timestamp ASC LIMIT ?)",
                    arguments: [overflow]
                )
            }
        }
    }

    func events(since: Date?, kind: EventKind?, limit: Int) throws -> [AccessEvent] {
        try queue.read { db in
            var sql = "SELECT json FROM events"
            var clauses: [String] = []
            var arguments: [DatabaseValueConvertible] = []
            if let since {
                clauses.append("timestamp >= ?")
                arguments.append(since.timeIntervalSince1970)
            }
            if let kind {
                clauses.append("kind = ?")
                arguments.append(kind.rawValue)
            }
            if !clauses.isEmpty {
                sql += " WHERE " + clauses.joined(separator: " AND ")
            }
            sql += " ORDER BY timestamp DESC LIMIT ?"
            arguments.append(limit)
            let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments))
            return try rows.map { row in
                let json: String = row["json"]
                return try decoder.decode(AccessEvent.self, from: Data(json.utf8))
            }
        }
    }

    func bumpMetrics(at date: Date, kind: EventKind, category: RuleCategory?) throws {
        let minute = Int(date.timeIntervalSince1970) / 60
        let blocked = kind == .blocked ? 1 : 0
        let alerts = (kind == .attack || kind == .suspicious) ? 1 : 0
        try queue.write { db in
            try db.execute(
                sql: """
                INSERT INTO metric_buckets(minute, requests, blocked, alerts)
                VALUES(?, 1, ?, ?)
                ON CONFLICT(minute) DO UPDATE SET
                    requests = requests + 1,
                    blocked = blocked + excluded.blocked,
                    alerts = alerts + excluded.alerts
                """,
                arguments: [minute, blocked, alerts]
            )
            if let category, kind != .access {
                try db.execute(
                    sql: """
                    INSERT INTO metric_categories(minute, category, count)
                    VALUES(?, ?, 1)
                    ON CONFLICT(minute, category) DO UPDATE SET count = count + 1
                    """,
                    arguments: [minute, category.rawValue]
                )
            }
        }
    }

    func metrics(sinceMinute: Int) throws -> MetricsResponse {
        try queue.read { db in
            let points = try Row.fetchAll(
                db,
                sql: "SELECT minute, requests, blocked, alerts FROM metric_buckets WHERE minute >= ? ORDER BY minute ASC",
                arguments: [sinceMinute]
            ).map { row in
                MetricPoint(minute: row["minute"], requests: row["requests"], blocked: row["blocked"], alerts: row["alerts"])
            }
            let categories = try Row.fetchAll(
                db,
                sql: """
                SELECT category, SUM(count) AS total
                FROM metric_categories
                WHERE minute >= ?
                GROUP BY category
                ORDER BY total DESC
                """,
                arguments: [sinceMinute]
            ).compactMap { row -> CategoryMetric? in
                guard let category = RuleCategory(rawValue: row["category"]) else { return nil }
                return CategoryMetric(category: category, count: row["total"])
            }
            return MetricsResponse(points: points, categories: categories)
        }
    }

    func todayCounts() throws -> (requests: Int, blocked: Int, alerts: Int) {
        let start = Calendar.current.startOfDay(for: Date())
        let minute = Int(start.timeIntervalSince1970) / 60
        return try queue.read { db in
            let row = try Row.fetchOne(
                db,
                sql: """
                SELECT COALESCE(SUM(requests), 0) AS requests,
                       COALESCE(SUM(blocked), 0) AS blocked,
                       COALESCE(SUM(alerts), 0) AS alerts
                FROM metric_buckets WHERE minute >= ?
                """,
                arguments: [minute]
            )
            return (row?["requests"] ?? 0, row?["blocked"] ?? 0, row?["alerts"] ?? 0)
        }
    }

    func topAttackCountries(limit: Int) throws -> [CountryCount] {
        let events = try events(since: Calendar.current.startOfDay(for: Date()), kind: nil, limit: 5_000)
        var counts: [String: CountryCount] = [:]
        for event in events where event.kind != .access {
            let code = event.geo?.countryCode ?? "??"
            let name = event.geo?.countryName ?? "Desconhecido"
            var current = counts[code] ?? CountryCount(countryCode: code, countryName: name, count: 0)
            current.count += 1
            counts[code] = current
        }
        return counts.values.sorted { $0.count > $1.count }.prefix(limit).map { $0 }
    }

    func cursor(for path: String) throws -> (inode: UInt64, offset: UInt64)? {
        try queue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT inode, offset FROM tail_cursors WHERE path = ?", arguments: [path]) else {
                return nil
            }
            let inode: Int64 = row["inode"]
            let offset: Int64 = row["offset"]
            return (UInt64(inode), UInt64(offset))
        }
    }

    func saveCursor(path: String, inode: UInt64, offset: UInt64) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                INSERT INTO tail_cursors(path, inode, offset) VALUES(?, ?, ?)
                ON CONFLICT(path) DO UPDATE SET inode = excluded.inode, offset = excluded.offset
                """,
                arguments: [path, Int64(inode), Int64(offset)]
            )
        }
    }

    private func fetchJSON<T: Decodable>(_ type: T.Type, sql: String) throws -> [T] {
        try queue.read { db in
            try String.fetchAll(db, sql: sql).map { json in
                try decoder.decode(T.self, from: Data(json.utf8))
            }
        }
    }

    private func upsertJSON<T: Encodable>(table: String, id: String, value: T) throws {
        let json = try encode(value)
        try queue.write { db in
            try db.execute(
                sql: "INSERT INTO \(table)(id, json) VALUES(?, ?) ON CONFLICT(id) DO UPDATE SET json = excluded.json",
                arguments: [id, json]
            )
        }
    }

    private func encode<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        guard let json = String(data: data, encoding: .utf8) else {
            throw AgentError.rejected("Falha ao serializar registro")
        }
        return json
    }

    private static func ban(from row: Row) -> BanRecord {
        let expires: Double? = row["expires_at"]
        return BanRecord(
            id: row["id"],
            ip: row["ip"],
            kind: BanKind(rawValue: row["kind"]) ?? .temporary,
            reason: row["reason"],
            createdAt: Date(timeIntervalSince1970: row["created_at"]),
            expiresAt: expires.map { Date(timeIntervalSince1970: $0) },
            sourceRuleID: row["source_rule_id"],
            active: (row["active"] as Int) == 1
        )
    }
}
