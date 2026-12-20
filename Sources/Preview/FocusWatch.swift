import AppKit
import Columns

// Some apps retain a closed NSWindow and send no AX destruction notification.
@MainActor
final class FocusWatch {
    enum State { case stop, wait, check }
    enum Observation { case unchanged, gone, fading }

    private var timer: Timer?
    private let schedule: (Timer) -> Void
    private let observe: @MainActor (SavedWindow) -> Observation

    init(schedule: @escaping (Timer) -> Void = { RunLoop.main.add($0, forMode: .common) },
         observe: @escaping @MainActor (SavedWindow) -> Observation = FocusWatch.inspect) {
        self.schedule = schedule
        self.observe = observe
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func watch(_ record: SavedWindow?, state: @escaping @MainActor (SavedWindow) -> State,
               rescan: @escaping @MainActor (UInt32?) -> Void) {
        stop()
        guard let record else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated {
                switch state(record) {
                case .stop: self.stop()
                case .wait: return
                case .check:
                    switch self.observe(record) {
                    case .unchanged: return
                    case .gone:
                        // Rescanning can install a new watch synchronously.
                        self.stop()
                        rescan(nil)
                    case .fading: rescan(record.id)
                    }
                }
            }
        }
        timer.tolerance = 0.015
        self.timer = timer
        schedule(timer)
    }

    private static func inspect(_ record: SavedWindow) -> Observation {
        guard let owner = NSWorkspace.shared.frontmostApplication,
              owner.processIdentifier == record.pid || owner.bundleIdentifier == "com.apple.finder",
              let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, record.id)
                as? [[String: Any]] else { return .unchanged }
        let visible = rows.first?["kCGWindowIsOnscreen"] as? Bool == true
        if visible {
            guard owner.processIdentifier == record.pid, Window.isFading(rows.first),
                  Window.focusReading() == .missing, Window.hasNoWindows(record.pid) else { return .unchanged }
        }
        guard Desktop.currentID() == record.space else { return .unchanged }
        return visible ? .fading : .gone
    }
}
