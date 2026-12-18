import Foundation

public enum WriteMode: String, Sendable { case serial, parallel, adaptive, async }

public struct AdaptiveMotion {
    private var latency: [Int32: Double] = [:]
    public init() {}

    public mutating func observe(pid: Int32, ms: Double) {
        let sample = min(6, max(0, ms))
        latency[pid] = (latency[pid] ?? sample) * 0.75 + sample * 0.25
    }

    // Input follows the movement, front to back. A positive delay gives
    // the preceding column time to clear the gap. Never change geometry.
    public func delays(_ items: [(pid: Int32, x: CGFloat)], intervalMs: Double) -> [Int32: Double] {
        let cap = min(1.25, max(0, intervalMs * 0.2))
        var result = [Int32: Double]()
        var previous: Double?
        var lastX: CGFloat?
        var completion = 0.0
        for item in items {
            if item.x != lastX {
                if lastX != nil { previous = completion }
                lastX = item.x
                completion = 0
            }
            let cost = latency[item.pid] ?? 1
            let delay = min(cap, max(0, (previous.map { $0 + 0.35 } ?? cost) - cost))
            if result[item.pid] == nil { result[item.pid] = delay }
            completion = max(completion, cost + (result[item.pid] ?? 0))
        }
        return result
    }
}

public struct OverlapHistory {
    public private(set) var depths: [Double] = []
    public private(set) var durations: [Double] = []
    private var start: Double?
    public init() {}
    public mutating func sample(gap: Double?, at time: Double) {
        if let gap, gap < 0 {
            if start == nil { start = time }
            depths.append(-gap)
        } else if let start {
            durations.append(max(0, time - start) * 1000)
            self.start = nil
        }
    }
}
