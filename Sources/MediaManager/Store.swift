import Foundation
import SQLite3

enum MediaKind: String {
    case image, video, audio

    var icon: String {
        switch self {
        case .image: return "photo"
        case .video: return "film"
        case .audio: return "music.note"
        }
    }

    // A fixed list rather than system file types: macOS treats TypeScript ".ts" files as video.
    private static let byExtension: [String: MediaKind] = {
        var map: [String: MediaKind] = [:]
        for e in ["jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "webp", "bmp", "avif", "psd",
                  "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2"] { map[e] = .image }
        for e in ["mov", "mp4", "m4v", "avi", "mkv", "webm", "wmv", "flv", "mpg", "mpeg", "3gp", "mts", "m2ts"] { map[e] = .video }
        for e in ["mp3", "m4a", "wav", "aac", "flac", "aif", "aiff", "ogg", "opus", "wma"] { map[e] = .audio }
        return map
    }()

    static func of(_ url: URL) -> MediaKind? { byExtension[url.pathExtension.lowercased()] }
}

struct MediaItem: Identifiable, Equatable {
    var id: Int64 = 0
    var path: String
    var kind: MediaKind
    var size: Int64
    var inode: Int64
    var mediaDate: Date
    var organizedAt: Date?
    var tags: [String] = []

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var folder: URL { url.deletingLastPathComponent() }
    var dateTag: String { Self.tagFormat.string(from: mediaDate) }

    /// Everything a search looks at: name, tags, and the date written in a few ways.
    var searchText: String {
        ([url.lastPathComponent] + tags + [dateTag, Self.longFormat.string(from: mediaDate)])
            .joined(separator: "\n").searchNormalized
    }

    static let tagFormat = format("yyyy-MM-dd HH:mm")
    private static let longFormat = format("d MMMM yyyy EEEE")
    private static func format(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = pattern
        return f
    }
}

extension String {
    var searchNormalized: String { precomposedStringWithCanonicalMapping.lowercased() }
}

struct AppError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// The index: one SQLite table, one row per media file.
final class Store: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()

    init(folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard sqlite3_open(folder.appendingPathComponent("index.sqlite").path, &db) == SQLITE_OK else { throw lastError() }
        try run("PRAGMA journal_mode=WAL")
        try run("""
            CREATE TABLE IF NOT EXISTS items(
              id INTEGER PRIMARY KEY, path TEXT NOT NULL UNIQUE, kind TEXT NOT NULL, size INTEGER NOT NULL,
              inode INTEGER NOT NULL, media_date REAL NOT NULL, organized_at REAL, tags TEXT NOT NULL, search TEXT NOT NULL)
            """)
        try run("CREATE INDEX IF NOT EXISTS items_inode ON items(inode)")
        try run("CREATE INDEX IF NOT EXISTS items_date ON items(media_date)")
    }

    static var defaultFolder: URL {
        if let custom = ProcessInfo.processInfo.environment["MEDIA_MANAGER_DATA"] { return URL(fileURLWithPath: custom) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Media Manager")
    }

    // MARK: Scanning

    func contains(path: String) throws -> Bool {
        try !select("SELECT 1 FROM items WHERE path=?", [path]) { _ in true }.isEmpty
    }

    /// Adds a newly found file. Returns false if it is a known file that was renamed or moved outside the app,
    /// in which case its row (and tags) follow it to the new place.
    func add(_ item: MediaItem) throws -> Bool {
        lock.lock(); defer { lock.unlock() }
        if try contains(path: item.path) { return false }
        let twins = try items("WHERE inode=? AND size=?", [item.inode, item.size])
        if var moved = twins.first(where: { isGone($0.path) }) {
            moved.path = item.path
            try save(moved)
            return false
        }
        try run("""
            INSERT INTO items(path,kind,size,inode,media_date,organized_at,tags,search) VALUES(?,?,?,?,?,NULL,'',?)
            """, [item.path, item.kind.rawValue, item.size, item.inode, item.mediaDate.timeIntervalSince1970, item.searchText])
        return true
    }

    /// Forgets files that were never organized and no longer exist.
    func removeGone(under root: String) throws {
        let prefix = root.hasSuffix("/") ? root : root + "/"
        let rows = try select("SELECT id,path FROM items WHERE organized_at IS NULL AND substr(path,1,?)=?",
                              [prefix.unicodeScalars.count, prefix]) { (sqlite3_column_int64($0, 0), Self.text($0, 1)) }
        for (id, path) in rows where isGone(path) { try remove(id: id) }
    }

    func remove(id: Int64) throws { try run("DELETE FROM items WHERE id=?", [id]) }

    // MARK: Reading

    func unorganizedIDs() throws -> [Int64] {
        try select("SELECT id FROM items WHERE organized_at IS NULL ORDER BY media_date DESC, id") { sqlite3_column_int64($0, 0) }
    }

    func item(id: Int64) throws -> MediaItem? { try items("WHERE id=?", [id]).first }

    func counts() throws -> (total: Int, unorganized: Int) {
        try select("SELECT COUNT(*), COUNT(*)-COUNT(organized_at) FROM items") {
            (Int(sqlite3_column_int64($0, 0)), Int(sqlite3_column_int64($0, 1)))
        }.first ?? (0, 0)
    }

    /// Every word must match the name, a tag or the date. With no words, returns the most recent files.
    func search(_ text: String, from: Date? = nil, to: Date? = nil, limit: Int = 300) throws -> [MediaItem] {
        var conditions = ["1"], args: [Any] = []
        for word in text.searchNormalized.split(whereSeparator: \.isWhitespace) {
            conditions.append("instr(search,?)>0")
            args.append(String(word))
        }
        if let from { conditions.append("media_date>=?"); args.append(from.timeIntervalSince1970) }
        if let to { conditions.append("media_date<?"); args.append(to.timeIntervalSince1970) }
        args.append(limit)
        return try items("WHERE \(conditions.joined(separator: " AND ")) ORDER BY COALESCE(organized_at,media_date) DESC LIMIT ?", args)
    }

    /// Most used tags, leaving out the automatic date ones.
    func commonTags(limit: Int = 10) throws -> [String] {
        var uses: [String: Int] = [:]
        for tags in try select("SELECT tags FROM items WHERE tags<>''", row: { Self.text($0, 0) }) {
            for tag in tags.components(separatedBy: "\n") where MediaItem.tagFormat.date(from: tag) == nil { uses[tag, default: 0] += 1 }
        }
        return uses.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(limit).map(\.key)
    }

    // MARK: Organizing

    /// Renames and/or moves the file, then records its tags. Never overwrites another file.
    func organize(_ item: MediaItem, name: String, tags: [String], folder: URL?) throws -> MediaItem {
        let fm = FileManager.default
        guard fm.fileExists(atPath: item.path) else { throw AppError("This file is no longer at \(item.path).") }

        var clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix(".") { clean.removeFirst() }
        guard !clean.isEmpty else { throw AppError("Give the file a name.") }
        if clean == item.name.trimmingCharacters(in: .whitespacesAndNewlines) { clean = item.name }

        let target = freeURL(in: folder ?? item.folder, name: clean, ext: item.url.pathExtension, current: item.path)
        var updated = item
        updated.path = target.path
        updated.tags = tags
        updated.organizedAt = Date()
        if target.path != item.path { try fm.moveItem(at: item.url, to: target) }
        do {
            if let attributes = try? fm.attributesOfItem(atPath: target.path), let inode = attributes[.systemFileNumber] as? NSNumber {
                updated.inode = inode.int64Value
            }
            try save(updated)
        } catch {
            if target.path != item.path { try? fm.moveItem(at: target, to: item.url) }
            throw error
        }
        return updated
    }

    /// Moves the file to the Trash and forgets it. If the file is already gone, only forgets it.
    func trash(_ item: MediaItem) throws {
        if !isGone(item.path) { try FileManager.default.trashItem(at: item.url, resultingItemURL: nil) }
        try remove(id: item.id)
    }

    private func freeURL(in folder: URL, name: String, ext: String, current: String) -> URL {
        var n = 1
        while true {
            let base = n == 1 ? name : "\(name) \(n)"
            let url = folder.appendingPathComponent(ext.isEmpty ? base : "\(base).\(ext)")
            // Same file under different letter case is free to use.
            if url.path.lowercased() == current.lowercased() || !FileManager.default.fileExists(atPath: url.path) { return url }
            n += 1
        }
    }

    private func save(_ item: MediaItem) throws {
        lock.lock(); defer { lock.unlock() }
        // A scan running right now may have just indexed the file at its new path.
        try run("DELETE FROM items WHERE path=? AND id<>?", [item.path, item.id])
        try run("UPDATE items SET path=?, inode=?, organized_at=?, tags=?, search=? WHERE id=?",
                [item.path, item.inode, item.organizedAt?.timeIntervalSince1970 as Any,
                 item.tags.joined(separator: "\n"), item.searchText, item.id])
    }

    // MARK: SQLite

    private func items(_ clause: String, _ args: [Any] = []) throws -> [MediaItem] {
        try select("SELECT id,path,kind,size,inode,media_date,organized_at,tags FROM items " + clause, args) { s in
            let tags = Self.text(s, 7)
            return MediaItem(
                id: sqlite3_column_int64(s, 0), path: Self.text(s, 1), kind: MediaKind(rawValue: Self.text(s, 2)) ?? .image,
                size: sqlite3_column_int64(s, 3), inode: sqlite3_column_int64(s, 4),
                mediaDate: Date(timeIntervalSince1970: sqlite3_column_double(s, 5)),
                organizedAt: sqlite3_column_type(s, 6) == SQLITE_NULL ? nil : Date(timeIntervalSince1970: sqlite3_column_double(s, 6)),
                tags: tags.isEmpty ? [] : tags.components(separatedBy: "\n"))
        }
    }

    private static func text(_ s: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(s, column).map { String(cString: $0) } ?? ""
    }

    private func run(_ sql: String, _ args: [Any] = []) throws { _ = try select(sql, args) { _ in () } }

    private func select<T>(_ sql: String, _ args: [Any] = [], row: (OpaquePointer) -> T) throws -> [T] {
        lock.lock(); defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw lastError() }
        defer { sqlite3_finalize(statement) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, arg) in args.enumerated() {
            let n = Int32(i + 1)
            switch arg {
            case let v as String: sqlite3_bind_text(statement, n, v, -1, copy)
            case let v as Int: sqlite3_bind_int64(statement, n, Int64(v))
            case let v as Int64: sqlite3_bind_int64(statement, n, v)
            case let v as Double: sqlite3_bind_double(statement, n, v)
            default: sqlite3_bind_null(statement, n)
            }
        }
        var rows: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(row(statement))
            case SQLITE_DONE: return rows
            default: throw lastError()
            }
        }
    }

    private func lastError() -> AppError { AppError("Index error: " + String(cString: sqlite3_errmsg(db))) }
}

/// True only when the file is really missing, not when its disk is unplugged or access is denied.
func isGone(_ path: String) -> Bool {
    let parts = path.split(separator: "/")
    if parts.first == "Volumes", parts.count > 1, !FileManager.default.fileExists(atPath: "/Volumes/\(parts[1])") { return false }
    var info = stat()
    return lstat(path, &info) != 0 && errno == ENOENT
}
