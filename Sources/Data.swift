import Foundation
import SQLite3

struct Session: Equatable, Identifiable {
    let id: String
    let name: String
    let cwd: String
    let path: String
    let model: String
    let modified: Int
    let archived: Bool
    var account = ""
    var project: String { URL(fileURLWithPath: cwd).lastPathComponent }
}

struct Route: Equatable {
    let owner: String
    let id: String?
    let activity: Int
    let path: String
    init(owner: String, json: String, activity: Int) {
        self.owner = owner
        self.activity = activity
        let value = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)
        let raw = value as? String ?? (value as? [String: Any])?["route"] as? String ?? ""
        path = raw
        let parts = raw.prefix { $0 != "?" && $0 != "#" }.split(separator: "/")
        id = parts.count >= 2 && parts[0] == "local" ? String(parts[1]) : nil
    }
}

// Several signed-in accounts can leave independent, stale routes behind.
struct Focus {
    private var previous = [String: Route]()
    private var current: String?
    mutating func choose(_ routes: [Route], sessions: [Session]) -> String? {
        let times = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.modified) })
        let state = Dictionary(uniqueKeysWithValues: routes.map { ($0.owner, $0) })
        let changed = routes.filter { previous[$0.owner]?.path != $0.path }
        let active = routes.filter { $0.activity > (previous[$0.owner]?.activity ?? 0) }
        let candidates = !changed.isEmpty ? changed : active
        if !candidates.isEmpty || current.flatMap({ state[$0] }) == nil {
            current = (candidates.isEmpty ? routes : candidates).max {
                ($0.activity, times[$0.id ?? ""] ?? 0) < ($1.activity, times[$1.id ?? ""] ?? 0)
            }?.owner
        }
        previous = state
        return current.flatMap { state[$0]?.id }
    }
}

enum MonitorError: LocalizedError {
    case unavailable(String)
    var errorDescription: String? {
        switch self { case let .unavailable(message): return message }
    }
}

private func rows(_ url: URL, _ sql: String) throws -> [[String]] {
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
        throw MonitorError.unavailable("无法读取 " + url.lastPathComponent)
    }
    sqlite3_busy_timeout(db, 180)
    var stmt: OpaquePointer?
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
        throw MonitorError.unavailable("数据结构不兼容 · " + url.lastPathComponent)
    }
    var result = [[String]]()
    while true {
        switch sqlite3_step(stmt) {
        case SQLITE_ROW:
            result.append((0..<sqlite3_column_count(stmt)).map { i in
                sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
            })
        case SQLITE_DONE: return result
        default: throw MonitorError.unavailable("数据库忙，稍后重试")
        }
    }
}

struct Store {
    let root: URL
    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")) {
        self.root = root
    }
    func sessions() throws -> [Session] {
        let file = root.appendingPathComponent("state_5.sqlite")
        let columns = try rows(file, "PRAGMA table_info(threads)")
        let account = columns.contains { $0[1] == "creator_account_id" } ? "creator_account_id" : "NULL"
        let sql = """
        SELECT id,coalesce(nullif(name,''),substr(title,1,64)),cwd,rollout_path,model,updated_at,archived,\(account)
        FROM threads WHERE source NOT LIKE '%subagent%' AND (has_user_event=1 OR source='vscode')
        ORDER BY archived,updated_at DESC
        """
        return try rows(file, sql).map { row in
            Session(id: row[0], name: row[1].isEmpty ? "新会话" : row[1], cwd: row[2],
                    path: row[3], model: row[4], modified: Int(row[5]) ?? 0, archived: row[6] == "1", account: row[7])
        }
    }
    func routes() throws -> [Route] {
        let sql = """
        SELECT r.scope,r.value,(SELECT max(CAST(j.value AS INTEGER)) FROM settings a,
            json_each(CASE WHEN json_valid(a.value) THEN a.value ELSE '{}' END) j
            WHERE a.scope=r.scope AND a.key='thread-user-activity-times-v1')
        FROM settings r WHERE r.key='desktop-last-route-v1'
        """
        return try rows(root.appendingPathComponent(".codex-global-state.sqlite"), sql).map {
            Route(owner: $0[0], json: $0[1], activity: Int($0[2]) ?? 0)
        }
    }
    func logURL(_ session: Session) -> URL? {
        let file = URL(fileURLWithPath: session.path).resolvingSymlinksInPath()
        let home = root.resolvingSymlinksInPath().path
        guard file.pathExtension == "jsonl", ["sessions","archived_sessions"].contains(where: {
            file.path.hasPrefix(home + "/" + $0 + "/")
        }) else { return nil }
        return file
    }
}

struct Resets: Equatable {
    var fiveHour: Date?
    var weekly: Date?
    var fiveUsed: Double?
    var weekUsed: Double?
    var observed = ""

    // Codex emits quota-only token_count events with an empty info field.
    static func parse(_ limits: [String: Any], observed: String) -> Resets? {
        let id = limits["limit_id"] as? String ?? "codex"
        guard id == "codex" else { return nil }
        var resets = Resets(observed: observed)
        var recognized = false
        for key in ["primary", "secondary"] {
            guard let window = limits[key] as? [String: Any],
                  let minutes = window["window_minutes"] as? Int, minutes == 300 || minutes == 10080 else { continue }
            recognized = true
            guard let seconds = window["resets_at"] as? Int, seconds > 0, seconds < 100_000_000_000 else { continue }
            let date = Date(timeIntervalSince1970: TimeInterval(seconds))
            let used = (window["used_percent"] as? NSNumber)?.doubleValue
            if minutes == 300 {
                resets.fiveHour = date
                resets.fiveUsed = used
            } else {
                resets.weekly = date
                resets.weekUsed = used
            }
        }
        return recognized ? resets : nil
    }

    static func display(_ date: Date?, now: Date = Date(), detail: Bool = false,
                        zone: TimeZone = .autoupdatingCurrent) -> String {
        guard let date else { return "—" }
        guard date > now else { return "待更新" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = detail ? "yyyy-MM-dd HH:mm:ss" : "MM/dd HH:mm"
        return formatter.string(from: date)
    }
}

struct Usage: Equatable {
    var resets = Resets()
    var context: Int?
    var window: Int?
    var input = 0, cached = 0, output = 0, compactions = 0
    var measured = false
    var contextRatio: Double? {
        guard let context, let window, window > 0 else { return nil }
        return Double(context) / Double(window)
    }
    var hitRatio: Double? { input > 0 ? Double(cached) / Double(input) : nil }

    mutating func consume(_ line: Data) {
        guard line.range(of: Data("\"token_count\"".utf8)) != nil ||
              line.range(of: Data("\"compacted\"".utf8)) != nil else { return }
        typealias Object = [String: Any]
        guard let row = (try? JSONSerialization.jsonObject(with: line)) as? Object else { return }
        if row["type"] as? String == "compacted" {
            compactions += 1
            context = nil
            return
        }
        guard row["type"] as? String == "event_msg", let payload = row["payload"] as? Object,
              payload["type"] as? String == "token_count" else { return }
        if let limits = payload["rate_limits"] as? Object,
           let record = Resets.parse(limits, observed: row["timestamp"] as? String ?? "") {
            resets = record
        }
        guard let info = payload["info"] as? Object,
              let total = info["total_token_usage"] as? Object,
              let last = info["last_token_usage"] as? Object,
              let tokens = last["total_tokens"] as? Int, let count = total["input_tokens"] as? Int else { return }
        window = info["model_context_window"] as? Int
        context = tokens
        input = count
        cached = total["cached_input_tokens"] as? Int ?? 0
        output = total["output_tokens"] as? Int ?? 0
        measured = true
    }
}

// Read complete lines only. A partially written final event gets retried next tick.
struct LogCursor {
    private var offset: UInt64 = 0
    private var inode: UInt64 = 0
    private var carry = Data()
    private var dropping = false
    private(set) var usage = Usage()
    mutating func read(_ url: URL) throws -> Usage {
        let attr = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attr[.size] as? NSNumber)?.uint64Value ?? 0
        let node = (attr[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        if node != inode || size < offset { self = LogCursor(); inode = node }
        if offset == size { return usage }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: offset)
        while offset < size, let data = try handle.read(upToCount: Int(min(262144, size-offset))), !data.isEmpty {
            offset += UInt64(data.count)
            var start = data.startIndex
            while start < data.endIndex {
                let end = data[start...].firstIndex(of: 10) ?? data.endIndex
                if carry.count + end - start > 1_048_576 { dropping = true }
                if !dropping { carry.append(data[start..<end]) }
                if end < data.endIndex {
                    if !dropping { usage.consume(carry) }
                    carry.removeAll(keepingCapacity: false)
                    dropping = false
                }
                start = end + 1
            }
        }
        return usage
    }
}
