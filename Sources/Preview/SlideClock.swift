// One clock per destination. A new destination on a live display link starts unarmed.
struct SlideClock {
    private var pending: (event: Double, interval: Double)?
    private var origin: Double?
    private var elapsed = 0.0
    private var bridgeInterval: Double?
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
        if 2 * elapsed < duration { bridgeInterval = elapsed }
        return elapsed
    }

    // The first submission sampled one refresh ahead. Advance at most one more
    // interval, and leave the actual display callback in charge of the clock.
    mutating func bridge(at now: Double) -> Double? {
        guard let interval = bridgeInterval, let origin else { return nil }
        bridgeInterval = nil
        guard now >= origin + interval, now < origin + 2 * interval else { return nil }
        elapsed = 2 * interval
        return elapsed
    }

    mutating func sample(timestamp: Double, target: Double) -> Double {
        bridgeInterval = nil
        pending = nil
        isFirstCallback = false
        let start = origin ?? timestamp
        origin = start
        // An early callback may target a time before the already submitted position.
        elapsed = max(elapsed, target - start)
        return elapsed
    }
}
