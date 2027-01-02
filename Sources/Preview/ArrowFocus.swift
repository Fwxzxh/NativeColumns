import AppKit
import QuartzCore
import os

// A single serial lane prevents a superseded AX call from completing after
// the next destination's focus writes. Activation and AX writes run in order off the animation thread.
@MainActor
final class ArrowFocus {
    private let queue = DispatchQueue(label: "NativeColumns.arrowFocus", qos: .userInteractive)
    private var cancelled = OSAllocatedUnfairLock(initialState: false)
    private var task: Task<Void, Never>?

    private var moving = false
    private var waiting: CheckedContinuation<Void, Never>?

    func setMoving(_ active: Bool) {
        moving = active
        if !active { resumeFocus() }
    }

    private func resumeFocus() {
        let pending = waiting
        waiting = nil
        pending?.resume()
    }

    func waitForPositions() async {
        guard moving, !Task.isCancelled else { return }
        await withCheckedContinuation { waiting = $0 }
    }

    func cancel() {
        cancelled.withLock { $0 = true }
        task?.cancel()
        resumeFocus()
        task = nil
    }

    func submit(_ window: Window, activate: Bool, reason: String,
                valid: @escaping @MainActor () -> Bool, willActivate: @escaping @MainActor () -> Void) {
        let target = Target(ax: window.ax, pid: window.record.pid, app: window.app)
        let steps: [Operation] = activate ? [.activate, .main, .focus, .raise] : [.raise]
        replace { [weak self, queue] isCancelled in
            let start = CACurrentMediaTime()
            for step in steps {
                // Activation is independent of AX. Deliver the remaining focus
                // writes only when the position workers have drained.
                if step == .main || (!activate && step == .raise) {
                    await self?.waitForPositions()
                }
                guard !Task.isCancelled, valid() else { return }
                if step == .main { willActivate() }
                if step == .activate {
                    willActivate()
                    if window.app.isActive { continue }
                }
                let result = await withCheckedContinuation { (continuation: CheckedContinuation<Result?, Never>) in
                    queue.async {
                        guard !isCancelled() else {
                            continuation.resume(returning: nil)
                            return
                        }
                        let began = CACurrentMediaTime()
                        let ok = target.perform(step)
                        continuation.resume(returning: Result(start: began, end: CACurrentMediaTime(), success: ok))
                    }
                }
                guard let result else { return }
                Performance.shared.recordStage(step.stage, seconds: result.end - result.start)
                ZOrderTrace.shared.completed(window, step.rawValue, reason, start: result.start,
                                             end: result.end, success: result.success)
            }
            Performance.shared.recordStage(.focusApply, seconds: CACurrentMediaTime() - start)
        }
    }

    @discardableResult
    func replace(_ action: @escaping @MainActor (@escaping @Sendable () -> Bool) async -> Void) -> Task<Void, Never> {
        cancel()
        cancelled = OSAllocatedUnfairLock(initialState: false)
        let next = Task { @MainActor [cancelled] in
            guard !Task.isCancelled else { return }
            await action { cancelled.withLock { $0 } }
        }
        task = next
        return next
    }

    private struct Result: Sendable {
        let start, end: Double
        let success: Bool
    }

    private enum Operation: String, Sendable {
        case activate = "activate", main = "AXMain", focus = "AXFocusedWindow", raise = "AXRaise"
        var stage: Performance.Stage {
            switch self {
            case .activate: .focusActivate
            case .main: .focusMain
            case .focus: .focusWrite
            case .raise: .focusRaise
            }
        }
    }

    private struct Target: @unchecked Sendable {
        let ax: AXUIElement
        let pid: pid_t
        let app: NSRunningApplication

        func perform(_ step: Operation) -> Bool {
            switch step {
            case .activate:
                app.activate()
            case .main:
                AXUIElementSetAttributeValue(ax, kAXMainAttribute as CFString, kCFBooleanTrue) == .success
            case .focus:
                AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid),
                                             kAXFocusedWindowAttribute as CFString, ax) == .success
            case .raise:
                AXUIElementPerformAction(ax, kAXRaiseAction as CFString) == .success
            }
        }
    }
}
