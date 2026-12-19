import SwiftUI
import AppKit
@main struct LayoutCheck {
    @MainActor static func main() throws {
        let m = Model()
        let a = Session(id: "mock", name: "优化商品搜索与筛选", cwd: "/demo/storefront", path: "", model: "gpt-6", modified: 0, archived: false)
        let u = Usage(context: 108528, window: 258400, input: 327600, cached: 303358, output: 8542, compactions: 2, measured: true)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let demo = ResetLabels(Resets(fiveHour: cal.date(from: DateComponents(year: 2026, month: 8, day: 8, hour: 18, minute: 30)),
                                     weekly: cal.date(from: DateComponents(year: 2026, month: 8, day: 13, hour: 9, minute: 24)), fiveUsed: 37, weekUsed: 18), now: .distantPast)
        m.snapshot = Snapshot(sessions: [a], selected: a, usage: u, resets: demo, repo: Repository(branch: "feature/search-filter-improvements", changes: 3, ahead: 2, behind: 0), summaries: [a.id: u])
        @MainActor func draw<V:View>(_ v: V, _ file: String) throws -> Int {
            let r = ImageRenderer(content: v.background(Color.white).environment(\.colorScheme,.light))
            r.scale = 2
            guard let image = r.cgImage else { fatalError("Rendering failed") }
            let bitmap = NSBitmapImageRep(cgImage: image)
            try bitmap.representation(using:.png,properties:[:])!.write(to: URL(fileURLWithPath: ".build/"+file+".png"))
            print(file,bitmap.pixelsWide,bitmap.pixelsHigh)
            return bitmap.pixelsHigh
        }
        _ = try draw(Overview(model:m).padding(18).frame(width:392), "sample")
        let base = try draw(Strip(model:m), "bar")
        m.snapshot.resets = ResetLabels(Resets(fiveHour: .distantFuture, weekly: .distantFuture, fiveUsed: 0, weekUsed: 0))
        let full = try draw(Strip(model:m), "bar-full")
        precondition(full == base)
        m.snapshot.resets = demo
        m.snapshot.repo?.branch = "feature/checkout-flow-update-with-order-confirmation-and-loyalty-program-refactor"
        let long = try draw(Strip(model:m), "bar-long")
        m.snapshot.repo?.branch = "feature/" + String(repeating: "x", count: 190) + "_end"
        let huge = try draw(Strip(model:m), "bar-huge")
        precondition(long > base && huge > long)
        m.snapshot.repo = nil
        m.snapshot.resets = ResetLabels()
        _ = try draw(Strip(model:m), "bar-empty")
    }
}
