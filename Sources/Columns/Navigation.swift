import Foundation

extension Strip {
    // The previous frames already contain the row geometry. Rebase the entire
    // strip once, even when a burst reverses the direction of an active slide.
    public mutating func translating(_ frames: [UInt32: CGRect], focus: UInt32,
                                     in area: CGRect, gap: CGFloat = 12) -> [UInt32: CGRect]? {
        let ids = order
        guard frames.count == ids.count, ids.allSatisfy({ frames[$0] != nil }),
              let target = frames[focus] else { return nil }
        let box = area.insetBy(dx: gap, dy: gap)
        let shift = min(0, target.minX - box.minX) + max(0, target.maxX - box.maxX)
        guard shift != 0 else { return frames }
        offset += shift
        return frames.mapValues { $0.offsetBy(dx: -shift, dy: 0) }
    }
}

public struct LatencyStats {
    private var samples: [Double] = []
    public init() {}
    public mutating func append(_ elapsed: Double) {
        guard elapsed >= 0, elapsed.isFinite else { return }
        if samples.count == 256 { samples.removeFirst() }
        samples.append(elapsed * 1000)
    }

    public var summary: [String: Double] {
        guard !samples.isEmpty else { return ["count": 0] }
        func quantile(_ values: ArraySlice<Double>, _ p: Double) -> Double {
            values.sorted()[Int(ceil(Double(values.count)*p)) - 1]
        }
        let n = max(1, samples.count / 2)
        return ["count": Double(samples.count), "median": quantile(samples[...], 0.5),
                "p95": quantile(samples[...], 0.95),
                "firstHalfMedian": quantile(samples.prefix(n), 0.5),
                "lastHalfMedian": quantile(samples.suffix(n), 0.5)]
    }
}

// Coalesce obsolete display refreshes only. Never discard a key event or endpoint.
public struct FrameBudget {
    private var lastCost = 0.0
    private var skipped = false
    public init() {}
    public mutating func completed(cost: Double) { lastCost = cost }
    public mutating func shouldRender(now: Double, target: Double, interval: Double,
                                      first: Bool, final: Bool) -> Bool {
        let overloaded = target <= now || (interval > 0 && lastCost > interval * 0.8)
        skipped = !first && !final && !skipped && overloaded
        return !skipped
    }
}
