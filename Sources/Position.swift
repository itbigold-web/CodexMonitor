import CoreGraphics
import Foundation

struct BarDrag {
    let start: CGPoint
    let origin: CGPoint
    private(set) var moved = false

    mutating func destination(at pointer: CGPoint) -> CGPoint? {
        let dx = pointer.x - start.x, dy = pointer.y - start.y
        guard moved || dx*dx + dy*dy >= 9 else { return nil }
        moved = true
        return CGPoint(x: origin.x + dx, y: origin.y + dy)
    }
}

enum Placement {
    // Preserve the fraction of available travel, including positions outside the host.
    static func anchor(_ bar: CGRect, in host: CGRect) -> CGPoint {
        CGPoint(x: (bar.minX - host.minX) / max(1, host.width - bar.width),
                y: (bar.minY - host.minY) / max(1, host.height - bar.height))
    }

    static func position(_ anchor: CGPoint, in host: CGRect, size: CGSize) -> CGPoint {
        CGPoint(x: host.minX + anchor.x * max(1, host.width - size.width),
                y: host.minY + anchor.y * max(1, host.height - size.height))
    }

    static func visible(_ point: CGPoint, size: CGSize, screens: [CGRect]) -> CGPoint {
        // Clamp to the closest usable display, including those left of the primary.
        let candidates = screens.map { screen in
            CGPoint(x: max(screen.minX, min(point.x, screen.maxX-size.width)).rounded(),
                    y: max(screen.minY, min(point.y, screen.maxY-size.height)).rounded())
        }
        func distance(_ p: CGPoint) -> CGFloat { hypot(p.x-point.x, p.y-point.y) }
        return candidates.min { distance($0) < distance($1) } ?? point
    }
}
