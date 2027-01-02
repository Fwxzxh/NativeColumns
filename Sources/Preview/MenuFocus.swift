import AppKit
import Columns

// All coordinates are in the menu icon's flipped drawing space.
struct MenuPose: Equatable, Sendable {
    var focus: CGRect?
    var thumbs: [UInt32: CGRect]
    var marker: CGRect?

    init(cells: [DiagramCell], focus: UInt32?, compact: Bool, viewport: Range<CGFloat>?) {
        marker = viewport.map { CGRect(x: $0.lowerBound, y: 16.5, width: $0.upperBound - $0.lowerBound, height: 1.5) }
        thumbs = [:]
        for cell in cells {
            let box = Self.box(cell, compact: compact, marker: marker != nil)
            if let index = cell.tabs.firstIndex(of: cell.id), let first = cell.tabs.first {
                thumbs[first] = Self.thumb(box, index, cell.tabs.count)
            }
            if cell.id == focus { self.focus = Self.body(cell, box) }
        }
    }

    static func box(_ cell: DiagramCell, compact: Bool, marker: Bool) -> CGRect {
        cell.rect.insetBy(dx: compact ? 0.85 : 1.1, dy: 0.85)
            .offsetBy(dx: 0, dy: !compact && !marker ? 1 : 0)
    }

    static func body(_ cell: DiagramCell, _ box: CGRect) -> CGRect {
        cell.tabs.isEmpty ? box : box.divided(atDistance: 4.5, from: .minYEdge).remainder
    }

    static func thumb(_ box: CGRect, _ index: Int, _ count: Int) -> CGRect {
        let width = min(box.width / 2, max(1.6, box.width / CGFloat(count) - 0.7))
        let x = (box.width - width) * CGFloat(index) / CGFloat(max(1, count - 1))
        return CGRect(x: box.minX + x, y: box.minY, width: width, height: 2.5)
    }
}

extension MenuGlyph {
    var pose: MenuPose? {
        guard trusted, available, let diagram, diagram.count > 0 else { return nil }
        let size = CGSize(width: compact ? 22 : diagram.barWidth, height: 16)
        let cells = diagram.cells(size: size, compact: true, focus: focus)
        return MenuPose(cells: cells, focus: focus, compact: compact,
                        viewport: compact ? nil : diagram.viewport(in: cells))
    }
}

// Keep the native template and title stationary. Core Animation moves only
// the two indicators, without publishing a new status item on every frame.
@MainActor final class MenuIndicatorMotion {
    private let fill = CALayer()
    private let marker = CALayer()
    private let finish = DeferredWork()
    private var background: MenuGlyph?
    private var restore: DeferredWork.Action?

    func settled() {
        guard restore != nil else { return }
        finish.schedule(after: .milliseconds(500)) { [weak self] in self?.restore?() }
    }

    func cancel() {
        finish.cancel()
        restore = nil
        background = nil
        for layer in [fill, marker] {
            layer.removeAllAnimations()
            layer.removeFromSuperlayer()
        }
    }

    func move(_ button: NSStatusBarButton, from old: MenuGlyph, to next: MenuGlyph,
              final: NSImage, timing: Timing, following: Bool, inside diagram: CALayer? = nil) -> Bool {
        guard timing.duration > 0, let parent = diagram ?? button.layer, let cell = button.cell,
              let a = old.pose, var b = next.pose, let start = a.focus, let end = b.focus,
              start != end || a.marker != b.marker, (a.marker == nil) == (b.marker == nil)
        else { return false }
        let icon = cell.imageRect(forBounds: button.bounds)
        guard icon.width > 0, icon.height > 0 else { return false }
        // The incoming Space clips the icon at the title/image divider.
        let inset = diagram.map { button.bounds.midX + button.intrinsicContentSize.width / 2 - $0.bounds.width } ?? 0
        let x = icon.midX - final.size.width / 2 - inset
        let y = icon.midY - final.size.height / 2
        var color: CGColor?
        button.effectiveAppearance.performAsCurrentDrawingAppearance { color = NSColor.labelColor.cgColor }
        let samples = (0...32).map { index in
            let time = timing.duration * Double(index) / 32
            return following ? timing.columnSample(at: time).progress : timing.sample(at: time).progress
        }
        func place(_ layer: CALayer, _ source: CGRect, _ target: CGRect, radius: CGFloat) {
            func local(_ rect: CGRect) -> CGRect {
                let top = y + rect.minY
                let bottom = button.bounds.height - top - rect.height
                return CGRect(x: x + rect.minX, y: parent.isGeometryFlipped ? top : bottom,
                              width: rect.width, height: rect.height)
            }
            let origin = layer.presentation()?.frame ?? local(source)
            let destination = local(target)
            layer.backgroundColor = color
            layer.cornerRadius = radius
            layer.frame = destination
            if layer.superlayer == nil { parent.addSublayer(layer) }
            let shift = CAKeyframeAnimation(keyPath: "position")
            let resize = CAKeyframeAnimation(keyPath: "bounds")
            shift.values = samples.map { t in
                NSValue(point: CGPoint(x: origin.midX + (destination.midX - origin.midX) * t,
                                       y: origin.midY + (destination.midY - origin.midY) * t))
            }
            resize.values = samples.map { t in
                NSValue(rect: CGRect(x: 0, y: 0, width: origin.width + (destination.width - origin.width) * t,
                                     height: origin.height + (destination.height - origin.height) * t))
            }
            for animation in [shift, resize] {
                animation.duration = timing.duration
                layer.add(animation, forKey: animation.keyPath)
            }
        }
        place(fill, start, end, radius: min(1.7, end.width / 3, end.height / 3))
        if let source = a.marker, let target = b.marker {
            place(marker, source, target, radius: 0.75)
        }
        b.focus = nil
        // Reuse the outlines across consecutive moves. Compact diagrams can
        // pan to a different set of cells even when the layout is unchanged.
        let size = CGSize(width: final.size.width, height: 16)
        if diagram != nil || background?.diagram?.cells(size: size, compact: true, focus: background?.focus) !=
            next.diagram?.cells(size: size, compact: true, focus: next.focus) || background == nil {
            button.image = next.image(pose: b, movingIndicators: true)
        }
        background = next
        finish.cancel()
        // The Space transition owns the final bitmap and its handoff.
        if diagram != nil { return true }
        let complete: DeferredWork.Action = { [weak self, weak button] in
            self?.cancel()
            button?.image = final
        }
        if following {
            restore = complete
        } else {
            restore = nil
            finish.schedule(after: .milliseconds(Int(ceil(timing.duration * 1000))), complete)
        }
        return true
    }
}
