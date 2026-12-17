import Foundation

public enum ScrollMotion {
    public static let duration: TimeInterval = 0.30

    // Smoothstep has zero velocity at both endpoints.
    public static func progress(elapsed: TimeInterval) -> Double {
        let t = min(1, max(0, elapsed / duration))
        return t * t * (3 - 2 * t)
    }
}

extension Strip {
    public func showsFocusBorder(for id: UInt32, mode: WindowMode, onScreen: Set<UInt32>) -> Bool {
        guard mode == .tiled, onScreen.contains(id) else { return false }
        let members = order
        return members.contains(id) && members.contains { $0 != id && onScreen.contains($0) }
    }
}

// Interpolate before clipping so adjacent columns cross each edge at the same speed.
public struct ColumnPath {
    public let startX: CGFloat
    public let target: CGRect
    private let area: CGRect

    public init(current: CGRect, target: CGRect, area: CGRect, travel: CGFloat, interruptedX: CGFloat?) {
        self.area = area
        self.target = target
        let expected = interruptedX ?? (target.minX - travel)
        let projected = Self.project(expected, width: target.width, area: area)
        startX = abs(projected - current.minX) <= 2 ? expected : current.minX
    }

    // Follow the trailing edge of the previous column, including when a
    // single maximized tile shrinks to make room without scrolling.
    public static func opening(target: CGRect, area: CGRect, neighbor: CGRect,
                               destination: CGRect) -> ColumnPath? {
        let shift = destination.maxX - neighbor.maxX
        guard area.contains(target), neighbor.intersects(area), shift < -2,
              destination.maxX <= target.minX, destination.maxX > area.minX else { return nil }
        var start = target.offsetBy(dx: -shift, dy: 0)
        start.origin.x = project(start.minX, width: start.width, area: area)
        return ColumnPath(current: start, target: target, area: area, travel: shift, interruptedX: nil)
    }

    // A small lip in the existing outer gap keeps each window discoverable by
    // WindowServer. More distant columns tuck behind the nearest edge.
    private static func project(_ x: CGFloat, width: CGFloat, area: CGRect) -> CGFloat {
        let distance = max(0, x - area.maxX, area.minX - (x + width))
        let lip = max(1, 5 - floor(distance / max(1, area.width / 4)))
        return min(area.maxX - lip, max(area.minX + lip - width, x))
    }

    public func logicalX(_ progress: Double) -> CGFloat {
        startX + ((target.minX - startX) * progress).rounded()
    }

    public func frame(_ progress: Double) -> CGRect {
        var rect = target
        rect.origin.x = Self.project(logicalX(progress), width: rect.width, area: area)
        return rect
    }
}
