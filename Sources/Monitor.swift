import Foundation

struct Repository: Equatable {
    var branch: String
    var changes = 0
    var ahead: Int?
    var behind: Int?

    static func parse(_ status: String) -> Self? {
        var repo = Repository(branch: "")
        var oid = ""
        for line in status.split(separator: "\n") {
            if line.hasPrefix("# branch.head ") { repo.branch = String(line.dropFirst(14)) }
            else if line.hasPrefix("# branch.oid ") { oid = String(line.dropFirst(13).prefix(7)) }
            else if line.hasPrefix("# branch.ab ") {
                let ab = line.dropFirst(12).split(separator: " ")
                if ab.count == 2 { repo.ahead = Int(ab[0]); repo.behind = Int(ab[1].dropFirst()) }
            } else if !line.hasPrefix("#") { repo.changes += 1 }
        }
        if repo.branch == "(detached)" { repo.branch = "HEAD · " + oid }
        return repo.branch.isEmpty ? nil : repo
    }

    static func inspect(_ cwd: String) -> Self? {
        guard cwd.hasPrefix("/"), FileManager.default.fileExists(atPath: cwd) else { return nil }
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        task.arguments = ["--no-optional-locks", "-C", cwd, "-c", "core.fsmonitor=false",
                          "-c", "core.hooksPath=/dev/null", "status", "--porcelain=v2",
                          "--branch", "--ahead-behind", "--untracked-files=normal", "--ignore-submodules=all"]
        task.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin", "LC_ALL": "C",
                            "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 4, execute: timeout)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        timeout.cancel()
        return task.terminationStatus == 0 ? parse(String(decoding: data, as: UTF8.self)) : nil
    }
}

struct ResetLabels: Equatable {
    let five, week, fiveDetail, weekDetail: String
    let fiveRemaining, weekRemaining: Int?
    init(_ times: Resets = Resets(), now: Date = Date()) {
        func remaining(_ used: Double?, until reset: Date?) -> Int? {
            guard let used, used.isFinite, let reset, reset > now else { return nil }
            return Int(min(100, max(0, 100 - used)).rounded())
        }
        fiveRemaining = remaining(times.fiveUsed, until: times.fiveHour)
        weekRemaining = remaining(times.weekUsed, until: times.weekly)
        five = Resets.display(times.fiveHour, now: now)
        week = Resets.display(times.weekly, now: now)
        fiveDetail = Resets.display(times.fiveHour, now: now, detail: true)
        weekDetail = Resets.display(times.weekly, now: now, detail: true)
    }
}

struct Snapshot: Equatable {
    var sessions = [Session]()
    var selected: Session?
    var usage = Usage()
    var resets = ResetLabels()
    var repo: Repository?
    var notice: String?
    var summaries = [String: Usage]()
}

final class Reader {
    let store: Store
    var focus = Focus()
    private var logs = [String: LogCursor]()
    private var repo: Repository?
    private var directory = ""
    private var nextGit = Date.distantPast
    private var summaries = [String: Usage]()
    private var checked = [String: Int]()
    private var refreshed = Date.distantPast
    private var sessions = [Session]()

    init(store: Store = Store()) { self.store = store }
    private func usage(_ session: Session) -> Usage? {
        guard let url = store.logURL(session) else { return nil }
        return try? logs[session.path, default: LogCursor()].read(url)
    }

    func poll(pin: String?, history: Bool = false, force: Bool = false) -> Snapshot {
        var s = Snapshot()
        do {
            let routes = (try? store.routes()) ?? []
            if force || Date().timeIntervalSince(refreshed) >= 5 || sessions.isEmpty {
                sessions = try store.sessions()
                refreshed = Date()
            }
            s.sessions = sessions
            let auto = focus.choose(routes, sessions: sessions)
            let id = pin ?? auto
            if let id, !sessions.contains(where: { $0.id == id }) {
                sessions = try store.sessions()
                s.sessions = sessions
            }
            s.selected = sessions.first { $0.id == id }
            if let selected = s.selected {
                if let u = usage(selected) {
                    s.usage = u
                    summaries[selected.id] = u
                    if !u.measured { s.notice = "等待首次用量记录" }
                } else { s.notice = "此会话暂无可读的本地用量记录" }
                if selected.cwd != directory || Date() >= nextGit || force {
                    directory = selected.cwd
                    repo = Repository.inspect(directory)
                    nextGit = Date().addingTimeInterval(5)
                }
                s.repo = repo
            } else {
                s.notice = pin != nil ? "锁定的会话不可用，请恢复自动跟随" :
                    (routes.isEmpty ? "无法读取桌面端会话，请手动选择" : "请打开本地 Codex 会话，或从列表选择")
            }
            // Pinning an old thread should not replace the active account's reset times.
            if let active = sessions.first(where: { $0.id == auto }) ?? s.selected {
                let owner = active.account
                let recent = owner.isEmpty ? nil : sessions.first { !$0.archived && $0.account == owner }
                var latest = Resets()
                var candidates = [active]
                if let recent, recent.id != active.id { candidates.append(recent) }
                for candidate in candidates {
                    let data = candidate.id == s.selected?.id ? s.usage : usage(candidate)
                    if let data, data.resets.observed >= latest.observed { latest = data.resets }
                }
                s.resets = ResetLabels(latest)
            }
            if history {
                // Keep the active view responsive even with hundreds of large histories.
                let until = Date().addingTimeInterval(0.12)
                for item in sessions where item.id != s.selected?.id && checked[item.id] != item.modified {
                    summaries[item.id] = usage(item)
                    checked[item.id] = item.modified
                    if Date() >= until { break }
                }
            }
            s.summaries = summaries
        } catch { s.notice = error.localizedDescription }
        return s
    }
}

func percent(_ ratio: Double?, precision: Int = 0) -> String {
    guard let ratio else { return "—" }
    return String(format: "%.*f%%", precision, ratio * 100)
}
func countText(_ n: Int?) -> String {
    guard let n else { return "—" }
    return n.formatted(.number.locale(Locale(identifier: "en_US")))
}
