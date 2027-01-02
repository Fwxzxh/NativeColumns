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
    private static let maxLip: CGFloat = 5

    public init(current: CGRect, target: CGRect, area: CGRect, travel: CGFloat, interruptedX: CGFloat?) {
        self.area = area
        self.target = target
        let expected = interruptedX ?? (target.minX - travel)
        let projected = Self.project(expected, width: target.width, area: area)
        // Several logical positions share the same narrow edge strip.
        // A different exposed lip must not pull a distant column forward.
        let parkedLeft = expected + target.width <= area.minX &&
            current.maxX <= area.minX + Self.maxLip && current.maxX > area.minX
        let parkedRight = expected >= area.maxX &&
            current.minX >= area.maxX - Self.maxLip && current.minX < area.maxX
        startX = parkedLeft || parkedRight || abs(projected - current.minX) <= 2 ? expected : current.minX
    }

    // A snapshot can lag the last submitted move by one refresh. Rebase
    // uniform translations on the shared playhead, including parked tiles.
    public func redirected(at progress: Double, to destination: CGRect,
                           in bounds: CGRect, travel: CGFloat) -> ColumnPath? {
        guard bounds == area, target.offsetBy(dx: travel, dy: 0) == destination else { return nil }
        return ColumnPath(current: frame(progress), target: destination, area: area,
                          travel: travel, interruptedX: logicalX(progress))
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
        let lip = max(1, maxLip - floor(distance / max(1, area.width / 4)))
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
