import Foundation

/// Bound the span of requested and acknowledged positions on a shared
/// horizontal trajectory. Work in logical points, before edge projection.
public struct MotionLead {
    public static let limit: CGFloat = 112
    private let step: CGFloat
    private let distance: CGFloat
    private var playhead = 0.0

    public init(distance: CGFloat) {
        self.distance = abs(distance)
        // Leave one point for independent rounding of the two endpoints.
        step = distance == 0 ? .infinity : (Self.limit - 1) / abs(distance)
    }

    // Count at most one step of work in flight. Even a catch-up write
    // cannot give the other windows unlimited credit during a stall.
    public func reference(confirmed: CGFloat, submitted: CGFloat?) -> CGFloat {
        guard let submitted else { return confirmed }
        return min(confirmed + step, max(confirmed - step, submitted))
    }

    public func constrained(_ requested: CGFloat, confirmed: [CGFloat]) -> CGFloat {
        guard let first = confirmed.min(), let last = confirmed.max() else { return requested }
        return min(first + step, max(last - step, requested))
    }

    // Advance along the configured curve, including its deceleration, even
    // after a missed callback. Only outstanding writes need a separation limit.
    public mutating func sample(_ timing: Timing, elapsed: Double, interval: Double,
                                pending: [CGFloat]) -> (progress: Double, velocity: Double, limited: Bool) {
        let frame = interval > 0 ? interval : 1.0 / 60
        let target = min(elapsed, timing.duration)
        let next = max(playhead, min(target, playhead + frame * 1.12))
        let start = timing.columnSample(at: playhead).progress
        let average = distance * frame / max(frame, timing.duration)
        let stride = min(320, max(Self.limit - 1, 1.85 * average))
        let requested = timing.columnSample(at: next)
        let low = pending.max().map { min(start, $0 - step) } ?? -.infinity
        let high = pending.min().map { max(start, $0 + step) } ?? .infinity
        let travel = stride / max(1, distance)
        let lower = max(low, start - travel), upper = min(high, start + travel)
        if requested.progress >= lower && requested.progress <= upper {
            playhead = next
            return (requested.progress, requested.velocity, next < target)
        }

        // Invert just this frame's segment. Freezing the time while blocked
        // keeps the tail of the motion intact when the slow app catches up.
        var left = playhead, right = next
        for _ in 0..<10 {
            let middle = (left + right) / 2
            let value = timing.columnSample(at: middle).progress
            if value >= lower && value <= upper { left = middle } else { right = middle }
        }
        playhead = left
        let sample = timing.columnSample(at: left)
        return (sample.progress, sample.velocity, true)
    }
}
