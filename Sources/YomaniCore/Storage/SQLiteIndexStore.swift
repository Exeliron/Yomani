import Foundation
import SQLite3

public struct SearchHit: Identifiable, Hashable, Sendable {
    public let id: String
    public let day: LocalDay
    public let journalID: String
    public let title: String
    public let snippet: String
}

/// Zero-dependency ephemeral SQLite3 + FTS5 index cache stored in Application Support.
/// Rebuildable at any time from the Markdown vault; never placed inside iCloud/Google Drive.
public final class SQLiteIndexStore: @unchecked Sendable {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.yomani.sqliteIndex", qos: .userInitiated)
    private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(databaseURL: URL? = nil) throws {
        let url = databaseURL ?? Self.defaultDatabaseURL()
        let dir = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var handle: OpaquePointer?
        if sqlite3_open(url.path, &handle) != SQLITE_OK {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(handle)
            throw NSError(domain: "YomaniSQLite", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        self.db = handle
        try migrate()
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    public static func defaultDatabaseURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("Yomani", isDirectory: true)
            .appendingPathComponent("index.sqlite")
    }

    private func migrate() throws {
        let sql = """
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;

        CREATE TABLE IF NOT EXISTS entries (
            id TEXT PRIMARY KEY,
            file_path TEXT NOT NULL,
            journal_id TEXT NOT NULL,
            day TEXT NOT NULL,
            month_day TEXT NOT NULL,
            title TEXT NOT NULL,
            body_plain TEXT NOT NULL,
            tags_joined TEXT NOT NULL,
            location_name TEXT NOT NULL,
            weather_condition TEXT NOT NULL,
            music_title TEXT NOT NULL,
            word_count INTEGER NOT NULL,
            word_goal_met INTEGER NOT NULL,
            mood_score INTEGER,
            starred INTEGER NOT NULL,
            pinned INTEGER NOT NULL,
            has_media INTEGER NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_entries_day ON entries(day DESC);
        CREATE INDEX IF NOT EXISTS idx_entries_month_day ON entries(month_day);
        CREATE INDEX IF NOT EXISTS idx_entries_journal ON entries(journal_id);

        CREATE VIRTUAL TABLE IF NOT EXISTS entries_fts USING fts5(
            id UNINDEXED,
            title,
            body_plain,
            tags_joined,
            location_name,
            music_title,
            tokenize = 'unicode61'
        );
        """
        try execute(sql)
    }

    public func rebuild(from entries: [JournalEntry]) {
        queue.sync {
            do {
                try execute("BEGIN TRANSACTION;")
                try execute("DELETE FROM entries;")
                try execute("DELETE FROM entries_fts;")
                for entry in entries {
                    upsertUnlocked(entry)
                }
                try execute("COMMIT;")
            } catch {
                try? execute("ROLLBACK;")
            }
        }
    }

    public func upsert(_ entry: JournalEntry) {
        queue.sync {
            upsertUnlocked(entry)
        }
    }

    public func remove(entryID: String) {
        queue.sync {
            deleteUnlocked(entryID: entryID)
        }
    }

    /// Sub-50ms full-text search using SQLite FTS5 with highlighted snippet extraction.
    public func search(query: String, journalID: String? = nil, limit: Int = 100) -> [SearchHit] {
        let cleaned = sanitizeFTSQuery(query)
        guard !cleaned.isEmpty else { return [] }

        return queue.sync {
            guard let db else { return [] }
            var sql = """
            SELECT e.id, e.day, e.journal_id, e.title,
                   snippet(entries_fts, -1, '«', '»', '…', 20)
            FROM entries_fts
            JOIN entries e ON e.id = entries_fts.id
            WHERE entries_fts MATCH ?
            """
            if journalID != nil {
                sql += " AND e.journal_id = ?"
            }
            sql += " ORDER BY bm25(entries_fts), e.day DESC LIMIT ?;"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                return []
            }
            defer { sqlite3_finalize(stmt) }

            var bindIdx: Int32 = 1
            sqlite3_bind_text(stmt, bindIdx, cleaned, -1, SQLITE_TRANSIENT)
            bindIdx += 1
            if let journalID {
                sqlite3_bind_text(stmt, bindIdx, journalID, -1, SQLITE_TRANSIENT)
                bindIdx += 1
            }
            sqlite3_bind_int(stmt, bindIdx, Int32(limit))

            var hits: [SearchHit] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = columnText(stmt, 0)
                let dayStr = columnText(stmt, 1)
                let jID = columnText(stmt, 2)
                let title = columnText(stmt, 3)
                let snippet = columnText(stmt, 4)
                if let day = LocalDay(isoString: dayStr) {
                    hits.append(SearchHit(id: id, day: day, journalID: jID, title: title, snippet: snippet))
                }
            }
            return hits
        }
    }

    // MARK: - Internal SQLite Helpers

    private func upsertUnlocked(_ entry: JournalEntry) {
        deleteUnlocked(entryID: entry.id)
        guard let db else { return }

        let insertSQL = """
        INSERT INTO entries (
            id, file_path, journal_id, day, month_day, title, body_plain,
            tags_joined, location_name, weather_condition, music_title,
            word_count, word_goal_met, mood_score, starred, pinned, has_media
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK {
            let tagsJoined = entry.tags.joined(separator: " ")
            let locName = entry.location?.name ?? ""
            let weatherCond = entry.weather?.condition ?? ""
            let musicTitle = entry.music.map { "\($0.title) \($0.artist)" } ?? ""
            let hasMedia = !entry.referencedMediaRelativePaths.isEmpty

            sqlite3_bind_text(stmt, 1, entry.id, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, entry.relativePath, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, entry.journalID, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, entry.day.isoString, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, entry.day.monthDayKey, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 6, entry.displayTitle, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 7, entry.body, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 8, tagsJoined, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 9, locName, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 10, weatherCond, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 11, musicTitle, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 12, Int32(entry.wordCount))
            sqlite3_bind_int(stmt, 13, entry.wordGoalMet ? 1 : 0)
            if let mood = entry.mood?.score {
                sqlite3_bind_int(stmt, 14, Int32(mood))
            } else {
                sqlite3_bind_null(stmt, 14)
            }
            sqlite3_bind_int(stmt, 15, entry.starred ? 1 : 0)
            sqlite3_bind_int(stmt, 16, entry.pinned ? 1 : 0)
            sqlite3_bind_int(stmt, 17, hasMedia ? 1 : 0)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)

        let ftsSQL = """
        INSERT INTO entries_fts (id, title, body_plain, tags_joined, location_name, music_title)
        VALUES (?, ?, ?, ?, ?, ?);
        """
        var ftsStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, ftsSQL, -1, &ftsStmt, nil) == SQLITE_OK {
            sqlite3_bind_text(ftsStmt, 1, entry.id, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(ftsStmt, 2, entry.displayTitle, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(ftsStmt, 3, entry.body, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(ftsStmt, 4, entry.tags.joined(separator: " "), -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(ftsStmt, 5, entry.location?.name ?? "", -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(ftsStmt, 6, entry.music.map { "\($0.title) \($0.artist)" } ?? "", -1, SQLITE_TRANSIENT)
            sqlite3_step(ftsStmt)
        }
        sqlite3_finalize(ftsStmt)
    }

    private func deleteUnlocked(entryID: String) {
        guard let db else { return }
        for sql in ["DELETE FROM entries WHERE id = ?;", "DELETE FROM entries_fts WHERE id = ?;"] {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, entryID, -1, SQLITE_TRANSIENT)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    private func execute(_ sql: String) throws {
        guard let db else { return }
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "SQLite execution failed"
            sqlite3_free(errMsg)
            throw NSError(domain: "YomaniSQLite", code: 2, userInfo: [NSLocalizedDescriptionKey: msg])
        }
    }

    private func columnText(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: ptr)
    }

    private func sanitizeFTSQuery(_ raw: String) -> String {
        var terms: [String] = []
        var current = ""

        for ch in raw {
            if ch.isLetter || ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                terms.append("\"\(current)\"*")
                current = ""
            }
        }
        if !current.isEmpty {
            terms.append("\"\(current)\"*")
        }
        return terms.joined(separator: " AND ")
    }
}
