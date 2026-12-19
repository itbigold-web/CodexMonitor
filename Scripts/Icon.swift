import AppKit

func draw(_ size: Int, file: String) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let g = NSGraphicsContext.current!.cgContext
    g.scaleBy(x: CGFloat(size)/1024, y: CGFloat(size)/1024)
    let body = NSBezierPath(roundedRect: NSRect(x: 99, y: 99, width: 826, height: 826), xRadius: 186, yRadius: 186)
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -12), blur: 34, color: NSColor.black.withAlphaComponent(0.26).cgColor)
    NSColor.black.setFill()
    body.fill()
    g.restoreGState()
    NSGradient(starting: NSColor(srgbRed: 0.055, green: 0.12, blue: 0.18, alpha: 1),
               ending: NSColor(srgbRed: 0.075, green: 0.36, blue: 0.34, alpha: 1))!.draw(in: body, angle: 70)
    NSColor.white.withAlphaComponent(0.16).setStroke()
    body.lineWidth = 8
    body.stroke()
    let ring = NSBezierPath()
    ring.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: 280, startAngle: 25, endAngle: 155)
    ring.move(to: NSPoint(x: 258.2, y: 393.7))
    ring.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: 280, startAngle: 205, endAngle: 335)
    ring.lineCapStyle = .round
    ring.lineWidth = 43
    NSColor(srgbRed: 0.27, green: 0.78, blue: 0.70, alpha: 0.46).setStroke()
    ring.stroke()
    let line = NSBezierPath()
    line.move(to: NSPoint(x: 210, y: 506))
    for (x,y) in [(355,506),(441,660),(545,348),(629,528),(814,528)] {
        line.line(to: NSPoint(x: x, y: y))
    }
    line.lineCapStyle = .round
    line.lineJoinStyle = .round
    line.lineWidth = 62
    NSColor(srgbRed: 0.48, green: 1, blue: 0.83, alpha: 1).setStroke()
    line.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
}
for n in [16,32,128,256,512] {
    let file = ".build/Monitor.iconset/icon_\(n)x\(n)"
    try draw(n, file: file+".png")
    try draw(n*2, file: file+"@2x.png")
}

// ICNS chunks store the PNG bytes with a four-byte tag and big-endian chunk size.
func chunk(_ tag: String, _ body: Data) -> Data {
    var length = UInt32(body.count + 8).bigEndian
    return Data(tag.utf8) + Data(bytes: &length, count: 4) + body
}
var content = Data()
for (tag, n, retina) in [("icp4",16,false),("icp5",32,false),("ic07",128,false),
                         ("ic08",256,false),("ic09",512,false),("ic10",512,true),
                         ("ic11",16,true),("ic12",32,true),("ic13",128,true),("ic14",256,true)] {
    let p = ".build/Monitor.iconset/icon_\(n)x\(n)" + (retina ? "@2x" : "") + ".png"
    content.append(chunk(tag, try Data(contentsOf: URL(fileURLWithPath: p))))
}
try chunk("icns", content).write(to: URL(fileURLWithPath: ".build/Codex Monitor.app/Contents/Resources/Monitor.icns"))
