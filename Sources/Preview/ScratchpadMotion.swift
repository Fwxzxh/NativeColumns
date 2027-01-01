import AppKit
import Columns
import QuartzCore

struct ScratchpadTransition {
    let from: Double
    let opening: Bool

    var target: Double { opening ? 1 : 0 }

    func duration(speed: Double) -> TimeInterval {
        0.15 * max(0.35, abs(target - from)) / speed
    }

    func value(at progress: Double) -> Double {
        let t = min(1, max(0, progress))
        // Play the same trajectory backwards on dismissal.
        let u = opening ? 1 - t : t
        let displacement = u * u * (1 + 0.65 * (1 - u))
        let eased = opening ? 1 - displacement : displacement
        return from + (target - from) * eased
    }

    static func offset(distance: CGFloat, amount: Double) -> CGFloat {
        // External apps round half points differently. Give the entire group
        // one integral displacement while keeping the shade and marker continuous.
        (distance * (1 - amount)).rounded()
    }

    static func travel(_ frames: [CGRect], in area: CGRect) -> CGFloat {
        guard let bottom = frames.map(\.maxY).max(), frames.allSatisfy(area.contains) else { return 0 }
        return min(22, floor(area.maxY - bottom))
    }
}

@MainActor
final class ScratchpadMotion: NSObject {
    private struct Track {
        let window: Window
        let frame: CGRect
        var offset: CGFloat = 0
    }

    private let workers = AsyncBatch<PositionJob, PositionResult>()
    var animating: Bool { link != nil }
    private var tracks: [Track] = []
    private var distance: CGFloat = 0
    private var link: CADisplayLink?
    private let deadline = DeferredWork()
    private var start: CFTimeInterval = 0
    private var duration: Double = 0
    private var transition = ScratchpadTransition(from: 0, opening: true)
    private var amount = 1.0
    private var completion: (() -> Void)?
    private let shade = ScratchpadShade()
    var onVisibility: ((Double) -> Void)?

    var shadeEmpty: Bool { shade.empty }
    var shadeVisible: Bool { shade.isVisible }

    var dim = 0.32
    func configureEmpty(add: @escaping () -> Void, dismiss: @escaping () -> Void) {
        shade.onAdd = add
        shade.onDismiss = dismiss
    }

    func showShade(below id: UInt32?) {
        shade.alphaValue = amount
        shade.show(below: id, dim: dim)
        onVisibility?(amount)
    }

    func dismissShade() {
        shade.orderOut(nil)
        onVisibility?(0)
    }
    var closing: Bool { link != nil && !transition.opening }

    func animate(_ windows: [Window], in area: CGRect, opening: Bool, speed: Double,
                 completion: (() -> Void)? = nil) {
        let reversing = link != nil
        link?.invalidate()
        link = nil
        self.completion = completion
        guard speed > 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let screen = NSScreen.screens.first else {
            finish(visible: opening)
            return
        }
        if !reversing {
            amount = opening ? 0 : 1
        }
        if !reversing && !windows.isEmpty {
            // Individual queries omit hidden windows. Read the whole group in one snapshot.
            let rows = CGWindowListCopyWindowInfo(.optionAll, 0) as? [[String: Any]] ?? []
            let frames = windows.compactMap { window -> CGRect? in
                guard let row = rows.first(where: { $0["kCGWindowNumber"] as? UInt32 == window.id }),
                      let bounds = row["kCGWindowBounds"] as? NSDictionary
                    else { return nil }
                return CGRect(dictionaryRepresentation: bounds)
            }
            if frames.count == windows.count {
                distance = ScratchpadTransition.travel(frames, in: area)
                tracks = zip(windows, frames).map { Track(window: $0, frame: $1) }
            }
        }
        transition = ScratchpadTransition(from: amount, opening: opening)
        duration = transition.duration(speed: speed)
        apply(amount)
        start = 0
        let display = screen.displayLink(target: self, selector: #selector(tick(_:)))
        let fps = Float(screen.maximumFramesPerSecond)
        if fps > 60 {
            display.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: fps, preferred: fps)
        }
        link = display
        display.add(to: .main, forMode: .common)
        // A sleeping display can suspend ticks indefinitely, even mid-transition.
        deadline.schedule(after: .milliseconds(Int(duration * 1000) + 100)) { [weak self] in
            self?.finish(visible: opening)
        }
    }

    @objc private func tick(_ display: CADisplayLink) {
        guard display === link else { return }
        if start == 0 { start = display.targetTimestamp - display.duration }
        let t = (display.targetTimestamp - start) / duration
        if t >= 1 {
            if !transition.opening { apply(0) }
            finish(visible: transition.opening)
        } else {
            apply(transition.value(at: t), asynchronous: true)
        }
    }

    private func apply(_ value: Double, asynchronous: Bool = false) {
        amount = value
        shade.alphaValue = value
        if shade.isVisible { onVisibility?(value) }
        // Stop driving a window as soon as the user starts dragging it.
        if NSEvent.pressedMouseButtons & 1 != 0 {
            if let cursor = CGEvent(source: nil)?.location {
                tracks.removeAll { $0.frame.offsetBy(dx: 0, dy: $0.offset).contains(cursor) }
            }
        }
        // Never queue old frames behind a slow app. Drain before reversing,
        // hiding or restoring so a late write cannot move a settled window.
        accept(workers.collect(wait: !asynchronous))
        let offset = ScratchpadTransition.offset(distance: distance, amount: value)
        var jobs: [PositionJob] = []
        for (index, track) in tracks.enumerated() where track.offset != offset {
            let window = track.window
            guard !workers.isBusy(window.record.pid) else { continue }
            jobs.append(PositionJob(pid: window.record.pid, index: index, progress: value,
                                    frame: track.frame.offsetBy(dx: 0, dy: offset),
                                    ax: window.ax, bundle: window.app.bundleIdentifier ?? "unknown"))
        }
        guard !jobs.isEmpty else { return }
        if asynchronous {
            _ = workers.submit(jobs, pid: { $0.pid }) { $0.write() }
        } else {
            let results = ProcessBatch.run(jobs, pid: { $0.pid }) { $0.write() }
            accept(Array(zip(jobs, results)))
        }
    }

    private func accept(_ results: [(PositionJob, PositionResult)]) {
        for (job, result) in results {
            Performance.shared.motion.record(result.write)
            // A mouse drag can remove a track while its write is in flight.
            if result.write.success, let i = tracks.firstIndex(where: { $0.window.record.pid == job.pid }) {
                tracks[i].offset = job.frame.minY - tracks[i].frame.minY
            }
        }
    }

    func cancel() {
        completion = nil
        finish(visible: true)
    }

    private func finish(visible: Bool) {
        deadline.cancel()
        link?.invalidate()
        link = nil
        let done = completion
        completion = nil
        accept(workers.collect(wait: true))
        if !visible { dismissShade() }
        done?()
        // Put hidden windows back at rest so repeated toggles never accumulate offsets.
        apply(1)
        tracks.removeAll()
    }
}
