import AppKit
import SwiftUI

func preview() {
    let m = Model()
    let a = Session(id: "demo", name: "优化商品搜索与筛选", cwd: "/demo/storefront", path: "", model: "gpt-6", modified: 0, archived: false)
    let b = Session(id: "demo2", name: "整理发布说明", cwd: "/demo/docs", path: "", model: "gpt-6", modified: 0, archived: false)
    let u = Usage(context: 108528, window: 258400, input: 327600, cached: 303358, output: 8542, compactions: 2, measured: true)
    let git = Repository(branch: "feature/search-filter-improvements", changes: 3, ahead: 2, behind: 0)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = .current
    let demo = ResetLabels(Resets(fiveHour: cal.date(from: DateComponents(year: 2026, month: 8, day: 8, hour: 18, minute: 30)),
                                 weekly: cal.date(from: DateComponents(year: 2026, month: 8, day: 13, hour: 9, minute: 24)), fiveUsed: 37, weekUsed: 18), now: .distantPast)
    m.snapshot = Snapshot(sessions: [a,b], selected: a, usage: u, resets: demo, repo: git, summaries: [a.id: u, b.id: u])
    func capture<V: View>(_ view: V, _ name: String, _ width: CGFloat, _ height: CGFloat, dark: Bool = false) {
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.frame(width: width, height: height).background(Color(nsColor: .windowBackgroundColor)))
        window.contentView = host
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: rect)!
        host.cacheDisplay(in: rect, to: bitmap)
        try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/" + name + ".png"))
    }
    capture(Dashboard(model: m), "overview", 392, 584)
    func captureBar(_ name: String) {
        let view = Strip(model: m)
        let size = NSHostingView(rootView: view).fittingSize
        capture(view, name, ceil(size.width), ceil(size.height), dark: true)
    }
    captureBar("strip")
    m.page = 1
    capture(Dashboard(model: m), "history", 392, 584, dark: true)
    m.page = 2
    capture(Dashboard(model: m), "settings", 392, 584)
    m.page = 0
    m.snapshot.repo?.branch = "feature/long-name-and-details-for-issue-123456"
    captureBar("long")
    m.snapshot = Snapshot(notice: "请打开本地 Codex 会话，或从列表选择")
    capture(Dashboard(model: m), "empty", 392, 584)
    if let chat = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").first,
       let f = Geometry.chatFrame(chat) {
        print("Desktop window bounds detected", Int(f.width), Int(f.height))
    } else { print("No visible desktop window detected") }
    print("Rendered sample views")
}
