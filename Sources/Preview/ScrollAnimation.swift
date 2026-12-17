import AppKit
import QuartzCore
import Columns

@MainActor
final class ScrollAnimation: NSObject {
    private struct Slide {
        let window: Window
        let path: ColumnPath
        var lastX: CGFloat
    }

    private var link: CADisplayLink?
    private var startTime: CFTimeInterval?
    private var desktop: Desktop?
    private var slides: [Slide] = []
    private var progress: Double = 0
    private var timing = Timing(style: .instant, distance: 0)
    private var velocity = 0.0
    private var budget = FrameBudget()
    var stateChanged: ((Bool) -> Void)?
    var isRunning: Bool { link != nil }

    func cancel() {
        Performance.shared.abort()
        link?.invalidate()
        link = nil
        EnhancedUI.shared.update()
        slides.removeAll()
        startTime = nil
        desktop = nil
        progress = 0
        velocity = 0
        stateChanged?(false)
    }

    func apply(_ windows: [Window], frames: [UInt32: CGRect], desktop: Desktop,
               travel: CGFloat, style: MotionStyle, speed: Double, eventTime: Double?) {
        let animate = style != .instant && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let carry = self.desktop?.id == desktop.id ? velocity : nil
        var interrupted: [UInt32: CGFloat] = [:]
        if self.desktop?.id == desktop.id {
            for slide in slides { interrupted[slide.window.id] = slide.path.logicalX(progress) }
        }
        let reuse = animate && isRunning && self.desktop?.id == desktop.id
        if reuse {
            slides.removeAll(keepingCapacity: true)
            startTime = nil
            progress = 0
        } else if isRunning { cancel() }
        budget = FrameBudget()
        var immediateWrite = false
        let screen = NSScreen.screens.first
        for window in windows {
            guard let target = frames[window.id] else { continue }
            let start = window.record.frame
            guard start != target || interrupted[window.id] != nil else { continue }
            let path = ColumnPath(current: start, target: target, area: desktop.area,
                                  travel: travel, interruptedX: interrupted[window.id])
            let end = path.frame(1)
            if animate, screen != nil, start.size == target.size, start.minY == target.minY,
               start.minX != end.minX {
                slides.append(Slide(window: window, path: path, lastX: start.minX))
            } else if start != end {
                if !window.place(end, on: desktop) { NSSound.beep() }
                else { immediateWrite = true }
            }
        }
        guard let screen, !slides.isEmpty else {
            if reuse { cancel() }
            if immediateWrite {
                Performance.shared.begin(eventTime)
                Performance.shared.moved()
                Performance.shared.finish()
            }
            return
        }
        Performance.shared.begin(eventTime)
        let delta = slides.map { $0.path.target.minX - $0.path.startX }
            .max { abs($0) < abs($1) } ?? travel
        timing = Timing(style: style, speed: speed, distance: delta, velocity: carry)
        // The order is fixed for the transition. Traverse it backwards while braking.
        slides.sort { $0.path.target.minX < $1.path.target.minX }
        self.desktop = desktop
        EnhancedUI.shared.update(Set(slides.map { $0.window.app }))
        if reuse { return }
        let display = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link = display
        stateChanged?(true)
        display.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ display: CADisplayLink) {
        guard display === link else { return }
        guard let desktop else { cancel(); return }
        let now = CACurrentMediaTime()
        let first = startTime == nil
        let start = startTime ?? display.timestamp
        startTime = start
        let immediate = NSEvent.pressedMouseButtons != 0 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let elapsed = immediate ? timing.duration : max(now, display.targetTimestamp) - start
        guard budget.shouldRender(now: now, target: display.targetTimestamp,
                                  interval: display.targetTimestamp - display.timestamp,
                                  first: first, final: elapsed >= timing.duration) else {
            Performance.shared.skipped += 1
            return
        }
        defer { budget.completed(cost: CACurrentMediaTime() - now) }
        let sample = timing.sample(at: elapsed)
        progress = sample.progress
        velocity = sample.velocity
        var verifiedSpace = false
        for index in slides.indices {
            let i = velocity > 0 ? slides.count - 1 - index : index
            let slide = slides[i]
            var point = slide.path.frame(progress).origin
            guard point.x != slide.lastX else { continue }
            if !verifiedSpace {
                guard Desktop.currentID() == desktop.id else { cancel(); return }
                verifiedSpace = true
            }
            guard desktop.contains(slide.window.id), !slide.window.app.isTerminated,
                  let value = AXValueCreate(.cgPoint, &point),
                  AXUIElementSetAttributeValue(slide.window.ax, kAXPositionAttribute as CFString, value) == .success
            else {
                for item in slides { _ = item.window.place(item.path.frame(1), on: desktop) }
                cancel()
                return
            }
            Performance.shared.moved()
            slides[i].lastX = point.x
        }
        if progress >= 1 { Performance.shared.finish(); cancel() }
    }
}
