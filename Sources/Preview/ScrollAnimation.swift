import AppKit
import QuartzCore
import Columns

@MainActor
final class ScrollAnimation: NSObject {
    private struct Slide {
        let window: Window
        let path: ColumnPath
        let resize: ReflowPath?
        var last: CGRect
        var confirmed: CGFloat = 0
        var submitted: CGFloat?
    }

    private var link: CADisplayLink?
    private var clock = SlideClock()
    private let bridgeWork = DeferredWork()
    private var submittedBatch = false
    private var desktop: Desktop?
    private var slides: [Slide] = []
    private var progress: Double = 0
    private(set) var timing = Timing(style: .instant, distance: 0)
    private var velocity = 0.0
    private var mode = WriteMode.serial
    private let workers = AsyncBatch<PositionJob, PositionResult>()
    private var lead = MotionLead(distance: 0)
    private var pacing = AdaptiveMotion()
    private var intervalMs = 0.0
    private var budget = FrameBudget()
    private var validation = SlideValidation()

    func invalidateValidation() { validation = SlideValidation() }

    private func valid(_ window: Window, on desktop: Desktop) -> Bool {
        let final = progress >= 1
        return validation.permits(window.id, now: CACurrentMediaTime(), final: final) {
            desktop.contains(window.id) && !window.app.isTerminated
        }
    }
    struct Handoff {
        let source: SavedWindow
        let destination: Window
        let began: TimeInterval
    }

    private var clickMonitor: Any?
    private var localClickMonitor: Any?
    var handoff: Handoff? {
        didSet {
            if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
            if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
            clickMonitor = nil
            localClickMonitor = nil
            guard handoff != nil else { return }
            let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
                self?.cancelHandoffForClick()
            }
            localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                self?.cancelHandoffForClick()
                return event
            }
        }
    }
    private func cancelHandoffForClick() {
        guard handoff != nil else { return }
        handoff = nil
        onHandoffCancelled?()
    }

    var navigation: NavigationFlight?
    var onHandoffCancelled: (() -> Void)?
    var onHandoff: ((Handoff) -> Void)?
    var stateChanged: ((Bool) -> Void)?
    var isRunning: Bool { link != nil }

    nonisolated static func refreshRange(_ fps: Int) -> CAFrameRateRange? {
        guard fps > 60 else { return nil }
        return CAFrameRateRange(minimum: 60, maximum: Float(fps), preferred: Float(fps))
    }

    private func finish() {
        let pending = handoff
        Performance.shared.finish()
        cancel()
        if let pending { onHandoff?(pending) }
    }

    // Only an interruption must fence outstanding writes before another layout
    // can read geometry or move these same windows.
    func drain() {
        _ = accept(workers.collect(wait: true))
    }

    func cancel() {
        navigation = nil
        bridgeWork.cancel()
        drain()
        handoff = nil
        Performance.shared.abort()
        link?.invalidate()
        link = nil
        EnhancedUI.shared.update()
        slides.removeAll()
        clock = SlideClock()
        desktop = nil
        progress = 0
        velocity = 0
        stateChanged?(false)
    }

    func apply(_ windows: [Window], frames: [UInt32: CGRect], desktop: Desktop,
               travel: CGFloat, reflow: Bool, arrivals: Set<UInt32>,
               opening: UInt32?, style: MotionStyle, speed: Double, mode: WriteMode, eventTime: Double?) {
        navigation = nil
        bridgeWork.cancel()
        drain()
        // A replacement animation owns its own focus destination.
        handoff = nil
        let animate = style != .instant && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let resizing = slides.contains { $0.resize != nil }
        let carry = !resizing && self.desktop?.id == desktop.id ? velocity : nil
        var interrupted: [UInt32: CGFloat] = [:]
        if self.desktop?.id == desktop.id {
            for slide in slides where slide.resize == nil { interrupted[slide.window.id] = slide.path.logicalX(self.mode == .async ? slide.confirmed : progress) }
        }
        let reuse = animate && isRunning && self.desktop?.id == desktop.id
        if reuse {
            slides.removeAll(keepingCapacity: true)
            clock = SlideClock()
            progress = 0
        } else if isRunning { cancel() }
        invalidateValidation()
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
            // Size the new window once. Only its position follows the shared
            // display link, never the transient size of AppKit's opening frame.
            if arrivals.contains(window.id) {
                if animate, screen != nil, opening == window.id, NSEvent.pressedMouseButtons == 0,
                   let neighbor = windows.filter({ !arrivals.contains($0.id) &&
                       (frames[$0.id]?.maxX ?? .infinity) <= target.minX
                   }).max(by: { (frames[$0.id]?.maxX ?? 0) < (frames[$1.id]?.maxX ?? 0) }),
                   let destination = frames[neighbor.id],
                   let entry = ColumnPath.opening(target: target, area: desktop.area,
                                                  neighbor: neighbor.record.frame, destination: destination),
                   window.stageOpening(entry.frame(0), on: desktop) {
                    slides.append(Slide(window: window, path: entry, resize: nil, last: entry.frame(0)))
                } else if start != end { _ = window.place(end, on: desktop) }
                continue
            }
            if animate, screen != nil, reflow,
               let resize = ReflowPath(from: start, to: end, in: desktop.area) {
                slides.append(Slide(window: window, path: path, resize: resize, last: start))
            } else if animate, screen != nil, start.size == target.size, start.minY == target.minY,
               start.minX != end.minX {
                slides.append(Slide(window: window, path: path, resize: nil, last: start))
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
        self.mode = arrivals.isEmpty && !reflow && slides.allSatisfy { $0.resize == nil } ? mode : .serial
        if !reuse { pacing = AdaptiveMotion() }
        Performance.shared.motion.beginTransition()
        let delta = slides.map { $0.path.target.minX - $0.path.startX }
            .max { abs($0) < abs($1) } ?? travel
        lead = MotionLead(distance: delta)
        intervalMs = 1000 / Double(max(1, screen.maximumFramesPerSecond))
        // Keep the short timing for resizes, but allow enough frames for long slides.
        let distance = reflow ? copysign(max(320, abs(delta)), delta) : delta
        timing = Timing(style: style, speed: speed, distance: distance,
                        velocity: reflow ? nil : carry)
        // The order is fixed for the transition. Traverse it backwards while braking.
        slides.sort { $0.path.target.minX < $1.path.target.minX }
        self.desktop = desktop
        EnhancedUI.shared.update(Set(slides.map { $0.window.app }))
        if !reuse {
            let display = screen.displayLink(target: self, selector: #selector(tick(_:)))
            if let range = Self.refreshRange(screen.maximumFramesPerSecond) {
                display.preferredFrameRateRange = range
            }
            link = display
            stateChanged?(true)
            display.add(to: .main, forMode: .common)
        }
        // Retargets reuse the display link but have a fresh clock and first write.
        if let eventTime, self.mode == .async {
            clock.arm(event: eventTime, framesPerSecond: screen.maximumFramesPerSecond)
        }
        if let eventTime {
            Performance.shared.firstFrame.ready(event: eventTime, reused: reuse, at: CACurrentMediaTime())
        }
    }

    // Submit through the display tick’s per-PID workers before updating the menu.
    func startFirstFrame(for event: Double) {
        guard clock.isArmed, let desktop, link != nil, NSEvent.pressedMouseButtons == 0,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let now = CACurrentMediaTime()
        guard let elapsed = clock.start(event: event, now: now, duration: timing.duration) else { return }
        Performance.shared.firstFrame.tick(at: now, immediate: true)
        if 2 * elapsed < timing.duration {
            bridgeWork.schedule(after: .nanoseconds(Int((elapsed * 1e9).rounded(.up)))) { [weak self] in
                self?.bridgeFirstFrame()
            }
        }
        renderStartup(elapsed: elapsed, desktop: desktop)
    }

    private func bridgeFirstFrame() {
        guard let desktop, link != nil, mode == .async, NSEvent.pressedMouseButtons == 0,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        if workers.hasUnfinishedWork {
            Performance.shared.bridgeBusy += 1
        }
        guard let elapsed = clock.bridge(at: CACurrentMediaTime()) else { return }
        renderStartup(elapsed: elapsed, desktop: desktop)
        if submittedBatch { Performance.shared.bridgeSubmissions += 1 }
    }

    private func renderStartup(elapsed: Double, desktop: Desktop) {
        submittedBatch = false
        let done = render(elapsed: elapsed, desktop: desktop, immediate: false)
        guard link != nil else { return }
        if done { finish() }
    }

    @objc private func tick(_ display: CADisplayLink) {
        guard display === link else { return }
        guard let desktop else { cancel(); return }
        let now = CACurrentMediaTime()
        let first = clock.isFirstCallback
        if first {
            bridgeWork.cancel()
            Performance.shared.firstFrame.tick(at: now)
        }
        let immediate = NSEvent.pressedMouseButtons != 0 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let sample = clock.sample(timestamp: display.timestamp, target: max(now, display.targetTimestamp))
        let elapsed = immediate ? timing.duration : sample
        let target = display.targetTimestamp
        let interval = target - display.timestamp
        let stats = Performance.shared
        intervalMs = interval * 1000
        stats.motion.beginFrame(parallel: mode != .serial, adaptive: mode == .adaptive,
                                asynchronous: mode == .async)
        let renderFrame = budget.shouldRender(now: now, target: target, interval: interval,
                                              first: first, final: elapsed >= timing.duration)
        if !renderFrame { stats.skipped += 1 }
        let done = renderFrame && render(elapsed: elapsed, desktop: desktop, immediate: immediate)
        let end = CACurrentMediaTime()
        stats.motion.endFrame(start: now, end: end, target: target, interval: interval, skipped: !renderFrame)
        if renderFrame { budget.completed(cost: end - now) }
        if done { finish() }
    }

    // Keep focus handoff and teardown outside the frame timing.
    private func render(elapsed: Double, desktop: Desktop, immediate: Bool) -> Bool {
        let sample = timing.sample(at: elapsed)
        progress = sample.progress
        velocity = sample.velocity
        if mode != .serial { return renderParallel(desktop, elapsed: elapsed, immediate: immediate) }
        var verifiedSpace = false
        for index in slides.indices {
            let i = velocity > 0 ? slides.count - 1 - index : index
            let slide = slides[i]
            let frame = slide.resize?.frame(progress) ?? slide.path.frame(progress)
            guard frame != slide.last else { continue }
            if !verifiedSpace {
                guard Desktop.currentID() == desktop.id else { cancel(); return false }
                verifiedSpace = true
            }
            var point = frame.origin
            let applied: Bool
            if slide.resize != nil {
                applied = slide.window.place(frame, on: desktop, from: slide.last)
            } else if valid(slide.window, on: desktop),
                      let value = AXValueCreate(.cgPoint, &point) {
                applied = slide.window.writeGeometry(kAXPositionAttribute, value) == .success
            } else { applied = false }
            guard applied else { return settle(desktop) }
            Performance.shared.moved()
            slides[i].last = frame
        }
        return progress >= 1
    }
}

typealias PositionResult = (write: MotionTelemetry.Write, end: Double)

// Workers retain only the AX handle and immutable metadata. Each PID has
// one writer. Slide state and telemetry are updated on the main actor.
struct PositionJob: @unchecked Sendable {
    let pid: Int32
    let index: Int
    let progress: CGFloat
    let frame: CGRect
    let ax: AXUIElement
    let bundle: String

    func write() -> PositionResult {
        var point = frame.origin
        let value = AXValueCreate(.cgPoint, &point)
        let start = CACurrentMediaTime()
        let result = value.map { AXUIElementSetAttributeValue(ax, kAXPositionAttribute as CFString, $0) }
        let end = CACurrentMediaTime()
        return (.init(bundle: bundle, operation: "position",
                      ms: (end - start) * 1000, success: result == .success), end)
    }
}

extension ScrollAnimation {
    private func renderParallel(_ desktop: Desktop, elapsed: Double, immediate: Bool) -> Bool {
        if mode == .async {
            if !accept(workers.collect()) || immediate {
                guard desktop.isCurrent else { cancel(); return false }
                return settle(desktop)
            }
            if slides.count > 1 {
                let pending = slides.compactMap { slide -> CGFloat? in
                    guard let submitted = slide.submitted else { return nil }
                    return lead.reference(confirmed: slide.confirmed, submitted: submitted)
                }
                let next = lead.sample(timing, elapsed: elapsed, interval: intervalMs / 1000,
                                       pending: pending)
                Performance.shared.motion.leadLimited = next.limited
                progress = next.progress
                velocity = next.velocity
            }
            guard desktop.allowsSlide(final: progress >= 1) else { cancel(); return false }
        }
        var jobs: [PositionJob] = []
        for index in slides.indices {
            let i = velocity > 0 ? slides.count - 1 - index : index
            let slide = slides[i]
            let frame = slide.path.frame(progress)
            let window = slide.window
            guard frame != slide.last else {
                // A pinned window can advance logically without an AX call.
                // Never acknowledge a reversal while its old write is outstanding.
                if mode == .async && !workers.isBusy(window.record.pid) {
                    slides[i].confirmed = progress
                }
                continue
            }
            guard valid(window, on: desktop) else {
                return settle(desktop)
            }
            jobs.append(PositionJob(pid: window.record.pid, index: i, progress: progress, frame: frame,
                                    ax: window.ax, bundle: window.app.bundleIdentifier ?? "unknown"))
        }
        if mode == .async {
            // Compare against acknowledged positions. Even if a reversal returns
            // to the last acknowledged frame, wait for the in-flight move first.
            for job in jobs where !workers.isBusy(job.pid) {
                slides[job.index].submitted = job.progress
            }
            let deferred = workers.submit(jobs, pid: { $0.pid }) { $0.write() }
            submittedBatch = jobs.count > deferred
            Performance.shared.motion.deferredPositions = deferred
            return progress >= 1 && workers.isEmpty
        }
        guard !jobs.isEmpty else { return progress >= 1 }
        guard Desktop.currentID() == desktop.id else { cancel(); return false }
        let delays = mode == .adaptive && progress < 1
            ? pacing.delays(jobs.map { ($0.pid, $0.frame.minX) }, intervalMs: intervalMs) : [:]
        let start = CACurrentMediaTime()
        let writes = ProcessBatch.run(jobs, pid: { $0.pid }) { job in
            if let delay = delays[job.pid], delay > 0 {
                let remaining = delay / 1000 - (CACurrentMediaTime() - start)
                if remaining > 0 { Thread.sleep(forTimeInterval: remaining) }
            }
            return job.write()
        }
        if !accept(Array(zip(jobs, writes))) { return settle(desktop) }
        return progress >= 1
    }

    private func accept(_ results: [(PositionJob, PositionResult)]) -> Bool {
        guard !results.isEmpty else { return true }
        if let first = results.compactMap({ $0.1.write.success ? $0.1.end : nil }).min() {
            Performance.shared.moved(at: first)
        }
        for (job, result) in results {
            slides[job.index].submitted = nil
            let write = result.write
            Performance.shared.motion.record(write)
            if write.success {
                if mode == .adaptive { pacing.observe(pid: job.pid, ms: write.ms) }
                slides[job.index].last = job.frame
                slides[job.index].confirmed = job.progress
            }
        }
        return results.allSatisfy { $0.1.write.success }
    }

    private func settle(_ desktop: Desktop) -> Bool {
        drain()
        for item in slides { _ = item.window.place(item.path.frame(1), on: desktop, from: item.last) }
        return true
    }
}
