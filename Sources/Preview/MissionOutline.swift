import AppKit
import Columns

// WindowServer reports screen-to-window coordinates. CGWindowBounds
// already includes Mission Control scaling, so use the untransformed size
// from SLSGetWindowBounds when inverting the presentation transform.
struct MissionPath {
    static let revealDistance: CGFloat = 24

    // WindowServer uses a top-left origin, the panel uses a bottom-left origin.
    static func localBounds(frame: CGRect, destination: CGRect, base: CGRect) -> CGRect {
        CGRect(x: base.minX + frame.minX - destination.minX,
               y: base.minY + destination.maxY - frame.maxY,
               width: base.width + frame.width - destination.width,
               height: base.height + frame.height - destination.height)
    }

    private var previous: CGFloat?
    private var returning = false
    private(set) var entering: Bool

    init(entering: Bool = false) {
        self.entering = entering
    }

    // Follow the slow tail of the system spring. Use the most displaced edge
    // so a resize and a translation cannot cancel each other out.
    static func opacity(frame: CGRect, destination: CGRect, entering: Bool = false) -> CGFloat {
        let remaining = max(abs(frame.minX - destination.minX), abs(frame.minY - destination.minY),
                            abs(frame.maxX - destination.maxX), abs(frame.maxY - destination.maxY))
        // Entry accelerates quickly. Give it room to fade before the tile
        // reaches the overview, without changing the short exit tail.
        let limit = entering ? max(revealDistance, min(220, destination.width * 0.12)) : revealDistance
        let progress = 1 - sqrt(min(1, max(0, (remaining - 1) / (limit - 1))))
        return progress * progress * (3 - 2 * progress)
    }

    mutating func sample(_ transform: CGAffineTransform, destination: CGRect) -> CGRect? {
        guard transform.a.isFinite, transform.a >= 0.99, transform.a <= 100,
              abs(transform.a - transform.d) < 0.001,
              transform.b == 0, transform.c == 0,
              transform.tx.isFinite, transform.ty.isFinite else {
            self = MissionPath()
            return nil
        }
        let frame = CGRect(origin: .zero, size: destination.size).applying(transform.inverted())
        let distance = max(abs(frame.minX - destination.minX), abs(frame.minY - destination.minY),
                           abs(frame.width - destination.width), abs(frame.height - destination.height))
        defer { previous = distance }
        // Only the window that already had a ring may carry it into the overview.
        // Late notifications must not flash a ring on an already reduced tile.
        if entering {
            if Self.opacity(frame: frame, destination: destination, entering: true) > 0 { return frame }
            entering = false
            return nil
        }
        if let previous {
            // Fade back out along the same curve if a swipe reverses near the end.
            if distance > previous + 0.5, Self.opacity(frame: frame, destination: destination) == 0 {
                returning = false
            }
            if distance < previous - 0.5 { returning = true }
        }
        return returning ? frame : nil
    }
}

@MainActor
final class MissionOutline {
    private typealias Read = @convention(c) (Int32, UInt32, UnsafeMutablePointer<CGAffineTransform>) -> Int32
    private static let read = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSGetCatenatedWindowTransform")
        .map { unsafeBitCast($0, to: Read.self) }
    static func isShrinking(_ id: UInt32) -> Bool {
        var transform = CGAffineTransform.identity
        return read?(cid, id, &transform) == 0 && transform.a > 1.0001 && transform.d > 1.0001
    }

    private typealias Bounds = @convention(c) (Int32, UInt32, UnsafeMutablePointer<CGRect>) -> Int32
    private static let bounds = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSGetWindowBounds")
        .map { unsafeBitCast($0, to: Bounds.self) }
    private struct Target: Equatable {
        let id: UInt32
        let owner: pid_t
        let frame: CGRect
    }
    private var target: Target?
    private var path = MissionPath()
    private var link: CADisplayLink?
    private var panel: OutlinePanel?
    private weak var preferences: Preferences?

    func stop() {
        link?.invalidate()
        link = nil
        target = nil
        path = MissionPath()
        panel?.orderOut(nil)
    }

    func update(_ strip: Strip?, rows: [[String: Any]], screen: NSScreen, preferences: Preferences, enteringID: UInt32?) {
        guard Self.read != nil, preferences.trusted, preferences.outline, let strip,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let owner = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              case .window(let id) = Window.focusReading(pid: owner) else { stop(); return }
        var visible = Set<UInt32>()
        var destination = CGRect.zero
        for row in rows {
            guard row["kCGWindowLayer"] as? Int == 0,
                  let number = row["kCGWindowNumber"] as? UInt32,
                  let bounds = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.intersects(screen.frame) else { continue }
            if number == id, row["kCGWindowOwnerPID"] as? pid_t != owner { continue }
            visible.insert(number)
        }
        guard Self.bounds?(cid, id, &destination) == 0, !destination.isEmpty,
              destination.intersects(screen.frame),
              strip.showsFocusBorder(for: id, mode: .tiled, onScreen: visible) else {
            stop()
            return
        }
        let next = Target(id: id, owner: owner, frame: destination)
        guard next != target else { return }
        stop()
        path = MissionPath(entering: enteringID == id)
        target = next
        self.preferences = preferences
        tick()
        let display = screen.displayLink(target: self, selector: #selector(tick))
        link = display
        display.add(to: .main, forMode: .common)
    }

    @objc private func tick() {
        guard let target, let preferences else { stop(); return }
        var transform = CGAffineTransform.identity
        guard Self.read?(cid, target.id, &transform) == 0,
              let frame = path.sample(transform, destination: target.frame) else {
            if panel?.isVisible == true { panel?.orderOut(nil) }
            return
        }
        let opacity = MissionPath.opacity(frame: frame, destination: target.frame, entering: path.entering)
        guard opacity > 0 else {
            if panel?.isVisible == true { panel?.orderOut(nil) }
            return
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.owner else {
            stop()
            return
        }
        if panel == nil {
            let overlay = OutlinePanel()
            overlay.collectionBehavior = [.stationary, .ignoresCycle, .moveToActiveSpace]
            overlay.level = NSWindow.Level(rawValue: 21)
            panel = overlay
        }
        panel?.track(frame, destination: target.frame, opacity: opacity, id: target.id,
                     owner: target.owner, preferences: preferences, entering: path.entering)
    }
}
