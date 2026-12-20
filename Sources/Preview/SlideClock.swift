// One clock per destination. A new destination on a live display link starts unarmed.
struct SlideClock {
    private var pending: (event: Double, interval: Double)?
    private var origin: Double?
    private var elapsed = 0.0
    private(set) var isFirstCallback = true
    var isArmed: Bool { pending != nil }

    mutating func arm(event: Double, framesPerSecond: Int) {
        guard framesPerSecond > 0 else { return }
        pending = (event, 1 / Double(framesPerSecond))
    }

    mutating func start(event: Double, now: Double, duration: Double) -> Double? {
        guard let pending, pending.event == event, pending.interval < duration else { return nil }
        self.pending = nil
        origin = now
        elapsed = pending.interval
        return elapsed
    }

    mutating func sample(timestamp: Double, target: Double) -> Double {
        pending = nil
        isFirstCallback = false
        let start = origin ?? timestamp
        origin = start
        // An early callback may target a time before the already submitted position.
        elapsed = max(elapsed, target - start)
        return elapsed
    }
}
