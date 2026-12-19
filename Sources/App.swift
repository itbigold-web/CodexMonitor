import AppKit
import SwiftUI

enum Geometry {
    static func chatFrame(_ app: NSRunningApplication) -> CGRect? {
        guard let screens = NSScreen.screens.first,
              let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for item in info {
            guard (item[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier,
                  (item[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = item[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 460, rect.height >= 320 else { continue }
            return CGRect(x: rect.minX, y: screens.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }
}

// The overlay receives the first click even while Codex owns keyboard focus.
final class BarInput: NSView {
    var drag: BarDrag?
    var click: () -> Void = {}
    var drop: () -> Void = {}
    var finish: () -> Void = {}

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        drag = BarDrag(start: window.convertPoint(toScreen: event.locationInWindow), origin: window.frame.origin)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let point = drag?.destination(at: window.convertPoint(toScreen: event.locationInWindow)) else { return }
        NSCursor.closedHand.set()
        window.setFrameOrigin(point)
    }

    override func mouseUp(with event: NSEvent) {
        guard let gesture = drag else { return }
        drag = nil
        NSCursor.openHand.set()
        if gesture.moved { drop() } else { click() }
        finish()
    }
}

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    let model = Model()
    let reader = Reader()
    let queue = DispatchQueue(label: "local.codexmonitor.data", qos: .utility)
    let input = BarInput()
    var host: CGRect?
    var screens: [CGRect] { NSScreen.screens.map { $0.visibleFrame } }
    let defaults = UserDefaults.standard
    let popover = NSPopover()
    let bar = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Strip.width, height: 56),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    var pending = false
    private var measuredNames: [String]?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let id = Bundle.main.bundleIdentifier ?? "local.codexmonitor.app"
        if let existing = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            existing.activate(options: [])
            NSApp.terminate(nil)
            return
        }
        bar.level = .floating
        bar.backgroundColor = .clear
        bar.isOpaque = false
        bar.hasShadow = true
        bar.hidesOnDeactivate = false
        bar.isReleasedWhenClosed = false
        bar.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        bar.delegate = self
        let view = NSHostingView(rootView: Strip(model: model))
        view.sizingOptions = []
        let container = NSView(frame: NSRect(origin: .zero, size: bar.frame.size))
        bar.contentView = container
        for child in [view as NSView, input] {
            child.frame = container.bounds
            child.autoresizingMask = [.width, .height]
            container.addSubview(child)
        }
        input.toolTip = "拖动调整位置，单击查看详情"
        input.click = { [weak self] in self?.toggle() }
        input.drop = { [weak self] in self?.savePosition() }
        input.finish = { [weak self] in self?.updateUI() }
        popover.contentViewController = NSHostingController(rootView: Dashboard(model: model))
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        model.layout = { [weak self] in DispatchQueue.main.async { self?.updateUI() } }
        model.refresh = { [weak self] in self?.read(force: true) }
        model.show = { [weak self] in self?.toggle() }
        model.reset = { [weak self] in self?.resetPosition() }
        updateUI()
        read(force: true)
        let poll = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.read() }
        poll.tolerance = 0.1
        RunLoop.main.add(poll, forMode: .common)
        let move = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in self?.track() }
        move.tolerance = 0.05
        RunLoop.main.add(move, forMode: .common)
        if !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            DispatchQueue.main.asyncAfter(deadline: .now()+0.7) {
                if !self.popover.isShown { self.toggle() }
            }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { toggle() }
        return true
    }
    func read(force: Bool = false) {
        if model.busy { pending = pending || force; return }
        let pin = model.pin
        let list = popover.isShown && model.page == 1
        model.busy = true
        queue.async { [self] in
            let state = reader.poll(pin: pin, history: list, force: force)
            DispatchQueue.main.async { [self] in
                model.busy = false
                if pin == model.pin && model.snapshot != state {
                    model.snapshot = state
                    updateUI()
                }
                if pending { pending = false; read(force: true) }
            }
        }
    }
    func updateUI() {
        guard input.drag == nil, !popover.isShown else { return }
        let s = model.snapshot
        let names = [s.selected?.project ?? "", s.repo?.branch ?? "", String(s.repo?.changes ?? 0), model.pin ?? ""]
        if measuredNames != names {
            let size = NSHostingView(rootView: Strip(model: model)).fittingSize
            bar.setContentSize(NSSize(width: ceil(size.width), height: ceil(size.height)))
            measuredNames = names
        }
        track()
    }

    func place(_ point: CGPoint) {
        let origin = Placement.visible(point, size: bar.frame.size, screens: screens)
        if origin != bar.frame.origin { bar.setFrameOrigin(origin) }
        if !bar.isVisible { bar.orderFrontRegardless() }
    }

    func fallback() {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        place(CGPoint(x: visible.midX - bar.frame.width/2, y: visible.midY - bar.frame.height/2))
    }

    func track() {
        guard input.drag == nil, !popover.isShown else { return }
        if model.mode == .floating {
            if let saved = defaults.string(forKey: "floatOrigin") {
                place(NSPointFromString(saved))
            } else if let v = NSScreen.main?.visibleFrame {
                place(CGPoint(x: v.midX - bar.frame.width/2, y: v.maxY - 74))
            }
            return
        }
        guard let front = NSWorkspace.shared.frontmostApplication,
              ["com.openai.codex","com.openai.chat"].contains(front.bundleIdentifier ?? ""),
              let frame = Geometry.chatFrame(front) else {
            if bar.isVisible { bar.orderOut(nil) }
            return
        }
        host = frame
        if let anchor = defaults.string(forKey: "attachedAnchor") {
            place(Placement.position(NSPointFromString(anchor), in: frame, size: bar.frame.size))
        } else {
            let below = frame.minY - bar.frame.height - 3
            let outside = CGPoint(x: frame.midX - bar.frame.width/2, y: below)
            let fits = screens.contains { $0.contains(CGRect(origin: outside, size: bar.frame.size)) }
            place(CGPoint(x: outside.x, y: fits ? below : frame.minY + 5))
        }
    }

    func savePosition() {
        place(bar.frame.origin)
        if model.mode == .attached, let host {
            defaults.set(NSStringFromPoint(Placement.anchor(bar.frame, in: host)), forKey: "attachedAnchor")
        } else if model.mode == .floating {
            defaults.set(NSStringFromPoint(bar.frame.origin), forKey: "floatOrigin")
        }
    }

    func resetPosition() {
        defaults.removeObject(forKey: model.mode == .attached ? "attachedAnchor" : "floatOrigin")
        popover.performClose(nil)
        updateUI()
    }

    func toggle() {
        if popover.isShown { popover.performClose(nil); return }
        if !bar.isVisible { fallback() }
        guard let view = bar.contentView else { return }
        let edge: NSRectEdge = bar.frame.midY < (bar.screen?.visibleFrame.midY ?? 0) ? .maxY : .minY
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: edge)
        popover.contentViewController?.view.window?.makeKey()
    }
    func popoverDidClose(_ notification: Notification) { updateUI() }
}

@main struct Main {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        #if PREVIEW
        preview()
        return
        #else
        let delegate = Controller()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
        #endif
    }
}
