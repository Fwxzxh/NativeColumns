import Foundation

/// Bound the span of requested and acknowledged positions on a shared
/// horizontal trajectory. Work in logical points, before edge projection.
public struct MotionLead {
    public static let limit: CGFloat = 112
    private let step: CGFloat

    public init(distance: CGFloat) {
        // Leave one point for independent rounding of the two endpoints.
        step = distance == 0 ? .infinity : (Self.limit - 1) / abs(distance)
    }

    public func constrained(_ requested: CGFloat, confirmed: [CGFloat]) -> CGFloat {
        guard let first = confirmed.min(), let last = confirmed.max() else { return requested }
        return min(first + step, max(last - step, requested))
    }
}
