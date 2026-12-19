import CoreGraphics
import Foundation

@main struct Check {
    static func main() throws {
        var drag = BarDrag(start: CGPoint(x: 153, y: 221), origin: CGPoint(x: 40, y: 210))
        precondition(drag.destination(at: CGPoint(x: 155, y: 222)) == nil)
        precondition(drag.destination(at: CGPoint(x: 303, y: 315)) == CGPoint(x: 190, y: 304))
        precondition(drag.destination(at: drag.start) == drag.origin && drag.moved)
        let host = CGRect(x: 150, y: 100, width: 1200, height: 800)
        let screen = CGRect(x: 0, y: 20, width: 1720, height: 1000)
        let left = CGRect(x: -1440, y: -100, width: 1440, height: 900)
        for w in [CGFloat(274),406] {
            let size = CGSize(width: w, height: 33)
            for start in [CGPoint(x: 314, y: 728), CGPoint(x: 10, y: 20), CGPoint(x: -457, y: 50)] {
                let anchor = Placement.anchor(CGRect(origin: start, size: size), in: host)
                let moved = host.offsetBy(dx: 12, dy: 25)
                let target = Placement.position(anchor, in: moved, size: size)
                precondition(Placement.visible(target, size: size, screens: [screen,left]) == CGPoint(x: start.x+12,y:start.y+25))
            }
            let clipped = Placement.visible(CGPoint(x: 1850, y: 1222), size: size, screens: [screen])
            precondition(clipped == CGPoint(x: 1720-w, y: 987))
            let adjusted = Placement.position(CGPoint(x: 1, y: 0.5), in: host, size: size)
            precondition(adjusted.x + size.width == host.maxX)
        }
        print("PASS  click tolerance, free drag, host tracking, resize, external displays, bounds")
        let route = Route(owner: "a", json: #"{"route":"/local/existing"}"#, activity: 10)
        let other = Route(owner: "b", json: #""/local/old""#, activity: 2)
        let change = Route(owner: "a", json: #""/local/second?x=1""#, activity: 10)
        let leave = Route(owner: "a", json: #""/settings""#, activity: 10)
        var focus = Focus()
        precondition(focus.choose([route,other], sessions: []) == "existing")
        precondition(focus.choose([other,change], sessions: []) == "second")
        precondition(focus.choose([other,change], sessions: []) == "second")
        precondition(focus.choose([other,leave], sessions: []) == nil)
        precondition(focus.choose([other,route], sessions: []) == "existing")
        let log = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: log) }
        let data = Data(#"{"type":"event_msg","payload":{"type":"token_count","info":{"model_context_window":1000,"total_token_usage":{"input_tokens":10000,"cached_input_tokens":7200,"output_tokens":450},"last_token_usage":{"total_tokens":300}}}}"#.utf8)
        try data.dropLast().write(to: log)
        var c = LogCursor()
        var u = try c.read(log)
        precondition(!u.measured && u.hitRatio == nil)
        let writer = try FileHandle(forWritingTo: log)
        try writer.seekToEnd()
        try writer.write(contentsOf: Data("}\n".utf8))
        u = try c.read(log)
        precondition(u.contextRatio == 0.3 && u.hitRatio == 0.72 && u.output == 450)
        try writer.write(contentsOf: Data("{\"type\":\"compacted\"}\n".utf8))
        try writer.close()
        u = try c.read(log)
        precondition(u.compactions == 1 && u.context == nil)
        try (data + Data([10])).write(to: log, options: .atomic)
        u = try c.read(log)
        precondition(u.compactions == 0 && u.context == 300)
        let git = Repository.parse("# branch.head feature/check\n# branch.ab +12 -2\n1 changed\n? new\n")
        precondition(git == Repository(branch: "feature/check", changes: 2, ahead: 12, behind: 2))
        precondition(Repository.parse("# branch.oid 0abc123ffee\n# branch.head (detached)")?.branch == "HEAD · 0abc123")
        precondition(Repository.parse("") == nil)
        let neutral = Usage()
        precondition(neutral.contextRatio == nil && neutral.hitRatio == nil)
        precondition(percent(neutral.hitRatio) == "—")
        let longBranch = String(repeating: "x", count: 140)
        precondition(Repository.parse("# branch.head " + longBranch)?.branch == longBranch)
        precondition(Repository.inspect("/missing-directory-for-codex-monitor-test") == nil)
        var bad = Usage()
        bad.consume(Data(#"{"type":"response_item","payload":{"type":"token_count"}}"#.utf8))
        precondition(!bad.measured)
        precondition(Route(owner: "account", json: "{}", activity: 0).id == nil)
        precondition(Route(owner: "account", json: #""/cloud/example""#, activity: 0).id == nil)
        let local = Session(id: "fixture", name: "Demo", cwd: "/tmp", path: "/outside/session.jsonl", model: "", modified: 0, archived: false)
        precondition(Store(root: URL(fileURLWithPath: "/tmp/fixture")).logURL(local) == nil)
        print("PASS  empty metrics, long branch, no repo, cloud routes, path isolation")
        print("PASS  route switching, usage, partial writes, rotation, compression, Git")
        if CommandLine.arguments.contains("--live") {
            let reader = Reader()
            let s = reader.poll(pin: nil)
            print("local sessions", s.sessions.count, "selected matches running thread", s.selected?.id == ProcessInfo.processInfo.environment["CODEX_THREAD_ID"], "context",percent(s.usage.contextRatio), "cache",percent(s.usage.hitRatio))
            guard s.selected != nil, s.usage.measured else { throw MonitorError.unavailable(s.notice ?? "No usage") }
            let pinned = reader.poll(pin: s.sessions.first(where: { $0.id != s.selected?.id })?.id)
            print("manual selection",pinned.selected != s.selected, "auto follow restored",reader.poll(pin: nil).selected == s.selected)
            if let item = s.sessions.first(where: { $0.cwd != s.selected?.cwd && Repository.inspect($0.cwd) != nil }) {
                print("real repository",reader.poll(pin: item.id).repo != nil)
            }
        }
    }
}
