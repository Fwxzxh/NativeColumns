import AppKit

// WindowServer coordinates, front to back. Keep only geometry and IDs in memory.
struct FloatingMap: Equatable {
    struct Item: Equatable {
        let id: UInt32
        let frame: CGRect
    }

    let area: CGRect
    let windows: [Item]
    let focus: UInt32?

    @MainActor static func read(_ rows: [[String: Any]], area: CGRect, focus: UInt32?,
                                contains: (UInt32) -> Bool) -> Self {
        let windows = rows.compactMap { row -> Item? in
            guard row["kCGWindowLayer"] as? Int == 0,
                  (row["kCGWindowAlpha"] as? Double ?? 1) > 0,
                  let id = row["kCGWindowNumber"] as? UInt32,
                  let pid = row["kCGWindowOwnerPID"] as? pid_t, pid != getpid(),
                  let bounds = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width >= 48, frame.height >= 32, frame.intersects(area),
                  NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular,
                  contains(id) else { return nil }
            return Item(id: id, frame: frame.intersection(area))
        }
        return Self(area: area, windows: windows, focus: focus)
    }

    func cards(in screen: CGRect, limit: Int) -> [Item] {
        var visible = Array(windows.prefix(limit))
        if let index = windows.firstIndex(where: { $0.id == focus }), index >= limit {
            visible[limit - 1] = windows[index]
        }
        return visible.map { item in
            let w = min(screen.width, max(5, screen.width * item.frame.width / area.width))
            let h = min(screen.height, max(4, screen.height * item.frame.height / area.height))
            let x = screen.minX + (item.frame.midX - area.minX) * screen.width / area.width - w / 2
            let y = screen.minY + (item.frame.midY - area.minY) * screen.height / area.height - h / 2
            return Item(id: item.id, frame: CGRect(x: min(screen.maxX - w, max(screen.minX, x)),
                y: min(screen.maxY - h, max(screen.minY, y)), width: w, height: h))
        }
    }

    static func image(_ map: Self?, compact: Bool, previousWidth: CGFloat?) -> NSImage {
        let size = CGSize(width: compact ? 22 : max(24, previousWidth ?? 32), height: compact ? 16 : 18)
        let width = min(size.width - 2, 28)
        let screen = CGRect(x: (size.width - width) / 2, y: 1, width: width, height: size.height - 2)
        let cards = map?.cards(in: screen.insetBy(dx: 1.5, dy: 1.5), limit: compact ? 3 : 5) ?? []
        let image = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.setLineWidth(1)
            context.setLineCap(.round)
            context.setStrokeColor(NSColor.black.withAlphaComponent(cards.isEmpty ? 0.8 : 0.32).cgColor)
            if cards.isEmpty { context.setLineDash(phase: 0, lengths: [2, 2.5]) }
            context.addPath(CGPath(roundedRect: screen, cornerWidth: 3, cornerHeight: 3, transform: nil))
            context.strokePath()
            context.setLineDash(phase: 0, lengths: [])
            context.setStrokeColor(NSColor.black.withAlphaComponent(0.85).cgColor)
            context.setFillColor(NSColor.black.cgColor)
            for card in cards.reversed() {
                let path = CGPath(roundedRect: card.frame, cornerWidth: 1.4, cornerHeight: 1.4, transform: nil)
                // Knock out the window behind this one, including a thin transparent gutter.
                context.setBlendMode(.clear)
                context.setLineWidth(2)
                context.addPath(path)
                context.drawPath(using: .fillStroke)
                context.setBlendMode(.normal)
                context.setLineWidth(1)
                context.addPath(path)
                context.drawPath(using: card.id == map?.focus ? .fill : .stroke)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
