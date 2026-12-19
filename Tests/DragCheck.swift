import AppKit
import SwiftUI

// Use in-process AppKit events only. No global mouse events or system input.
func preview() {
    let frame = CGRect(x: 210, y: 230, width: 406, height: 33)
    let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
    panel.contentView = container
    let model = Model()
    let view = NSHostingView(rootView: Strip(model: model))
    view.sizingOptions = []
    let input = BarInput()
    for child in [view as NSView, input] {
        child.frame = container.bounds
        child.autoresizingMask = [.width, .height]
        container.addSubview(child)
    }
    var clicks = 0, drops = 0
    input.click = { clicks += 1 }
    input.drop = { drops += 1 }
    func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [],
                           timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    var previous: CGFloat = 0
    for name in ["main", "feature/" + String(repeating: "long-branch-", count: 12)] {
        model.snapshot.repo = Repository(branch: name, changes: 1)
        let measured = NSHostingView(rootView: Strip(model: model)).fittingSize
        print("Strip size", measured)
        precondition(measured.width == Strip.width && measured.height > previous)
        previous = measured.height
        panel.setContentSize(measured)
        let width = measured.width
        for x in [CGFloat(12),width/2,width-18] {
            precondition(container.hitTest(NSPoint(x:x,y:measured.height-5)) === input)
            let start = panel.frame.origin
            input.mouseDown(with: event(.leftMouseDown, x, 16))
            input.mouseDragged(with: event(.leftMouseDragged, x+1, 16))
            input.mouseUp(with: event(.leftMouseUp, x+1, 16))
            precondition(panel.frame.origin == start)
            input.mouseDown(with: event(.leftMouseDown, x, 16))
            input.mouseDragged(with: event(.leftMouseDragged, x+25, 36))
            input.mouseUp(with: event(.leftMouseUp, x, 16))
            precondition(panel.frame.origin == CGPoint(x:start.x+25,y:start.y+20))
        }
    }
    precondition(clicks == 6 && drops == 6)
    print("PASS  AppKit hit testing, click and drag from left, center and right at both heights")
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "local.codexmonitor.app")
    for app in apps {
        let version = app.bundleURL.flatMap { Bundle(url: $0) }?.object(forInfoDictionaryKey: "CFBundleShortVersionString")
        print("Monitor running", app.processIdentifier, version ?? "unknown")
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]]
        for w in windows ?? [] where (w[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier {
            if let bounds = w[kCGWindowBounds as String] as? [String: Any], let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) {
                print("Monitor window", rect)
            }
        }
    }
}
