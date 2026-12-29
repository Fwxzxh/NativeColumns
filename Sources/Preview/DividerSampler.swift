import Foundation

/// Sample between refreshes while dragging the handle. Native window edges
/// use the display link because their geometry comes from the window server.
@MainActor
final class DividerSampler {
    private var timer: Timer?

    static func interval(refreshRate: Int) -> TimeInterval {
        1 / (4 * Double(min(180, max(60, refreshRate))))
    }

    func start(refreshRate: Int, sample: @escaping @MainActor () -> Void) {
        stop()
        let interval = Self.interval(refreshRate: refreshRate)
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { sample() }
        }
        timer.tolerance = interval * 0.05
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}
