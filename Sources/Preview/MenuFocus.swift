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

    func toward(_ target: Self, focusProgress: CGFloat, viewportProgress: CGFloat) -> Self {
        func mix(_ a: CGRect?, _ b: CGRect?, _ t: CGFloat) -> CGRect? {
            guard let a, let b, t < 1 else { return b }
            if t <= 0 { return a }
            func lerp(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
            let x = lerp(a.minX, b.minX)
            return CGRect(x: x, y: lerp(a.minY, b.minY), width: lerp(a.maxX, b.maxX) - x,
                          height: lerp(a.height, b.height))
        }
        var result = target
        result.focus = mix(focus, target.focus, focusProgress)
        for (id, rect) in target.thumbs { result.thumbs[id] = mix(thumbs[id], rect, focusProgress) }
        result.marker = mix(marker, target.marker, viewportProgress)
        return result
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

@MainActor final class MenuFocus: NSObject {
    private var link: CADisplayLink?
    private weak var button: NSStatusBarButton?
    private var target: MenuGlyph?
    private var origin: MenuPose?
    private var destination: MenuPose?
    private(set) var shown: MenuPose?
    private var start = 0.0
    private var scroll: Double?
    private var focusDuration = 0.0
    private var markerDuration = 0.0
    private var curve = Timing(style: .native, distance: 1274)

    func cancel() {
        link?.invalidate()
        link = nil
        shown = nil
        target = nil
        scroll = nil
    }

    func move(_ button: NSStatusBarButton, from old: MenuGlyph, to next: MenuGlyph,
              timing: MenuTiming, style: MotionStyle, speed: Double, following: Bool) {
        let initial = shown ?? old.pose
        cancel()
        guard let initial, let final = next.pose, initial != final, let screen = NSScreen.screens.first,
              style != .instant, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        self.button = button
        origin = initial
        destination = final
        target = next
        start = CACurrentMediaTime()
        focusDuration = Double(timing.focusMS ?? 180) / 1000 / speed
        let markerMS = timing.viewportMS ?? 0
        markerDuration = markerMS == 0 ? focusDuration : Double(markerMS) / 1000 / speed
        if following && markerMS == 0 { scroll = 0 }
        curve = Timing(style: timing.focusCurve.flatMap { LiveSettings.styles[$0] } ?? style, distance: 1274)
        let display = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link = display
        draw(at: start)
        display.add(to: .main, forMode: .common)
    }

    func scrollProgress(_ value: Double) {
        guard scroll != nil else { return }
        scroll = min(1, max(0, value))
    }

    @objc private func tick(_ display: CADisplayLink) {
        guard link === display else { return }
        draw(at: display.targetTimestamp)
    }

    private func draw(at time: Double) {
        guard let button, let target, let origin, let destination else { cancel(); return }
        let elapsed = max(0, time - start)
        func sample(_ duration: Double) -> Double {
            guard duration > 0 else { return 1 }
            return curve.sample(at: elapsed / duration * curve.duration).progress
        }
        let focus = sample(focusDuration)
        let marker = scroll ?? sample(markerDuration)
        if (focus >= 1 && marker >= 1) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            button.image = target.image()
            cancel()
            return
        }
        let pose = origin.toward(destination, focusProgress: focus, viewportProgress: marker)
        if shown != pose {
            shown = pose
            button.image = target.image(pose: pose)
        }
    }
}
