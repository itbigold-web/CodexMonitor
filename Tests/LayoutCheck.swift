import SwiftUI
import AppKit
@main struct LayoutCheck {
    @MainActor static func main() throws {
        let m = Model()
        let a = Session(id: "mock", name: "优化商品搜索与筛选", cwd: "/demo/storefront", path: "", model: "gpt-6", modified: 0, archived: false)
        let u = Usage(context: 108528, window: 258400, input: 327600, cached: 303358, output: 8542, compactions: 2, measured: true)
        m.snapshot = Snapshot(sessions: [a], selected: a, usage: u, repo: Repository(branch: "feature/search", changes: 3, ahead: 2, behind: 0), summaries: [a.id: u])
        @MainActor func draw<V:View>(_ v: V, _ file: String) throws {
            let r = ImageRenderer(content: v.background(Color.white).environment(\.colorScheme,.light))
            r.scale = 2
            guard let image = r.cgImage else { return }
            let bitmap = NSBitmapImageRep(cgImage: image)
            try bitmap.representation(using:.png,properties:[:])!.write(to: URL(fileURLWithPath: ".build/"+file+".png"))
            print(file,bitmap.pixelsWide,bitmap.pixelsHigh)
        }
        try draw(Overview(model:m).padding(18).frame(width:382,height:340), "sample")
        try draw(Strip(model:m).frame(width:406,height:33), "bar")
        m.snapshot.repo?.branch = "test/very-long-branch-for-preview-coverage"
        try draw(Strip(model:m).frame(width:406,height:33), "bar-long")
    }
}
