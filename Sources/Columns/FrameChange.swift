import Foundation

public enum FrameChange: Equatable {
    case resize(CGSize)
    case move(CGPoint)

    // Some apps clamp resize requests to the space available at their current X.
    public static func steps(from current: CGRect, to target: CGRect, within area: CGRect) -> [FrameChange] {
        guard current.size != target.size, target.width <= area.width, !area.contains(target) else {
            return steps(from: current, to: target)
        }
        var staged = target
        staged.origin.x = max(area.minX, min(target.minX, area.maxX - target.width))
        return steps(from: current, to: staged) + steps(from: staged, to: target)
    }

    // Keep intermediate frames inside the screen when both endpoints fit.
    public static func steps(from current: CGRect, to target: CGRect) -> [FrameChange] {
        if current.origin == target.origin {
            return current.size == target.size ? [] : [.resize(target.size)]
        }
        let compact = CGSize(width: min(current.width, target.width),
                             height: min(current.height, target.height))
        var steps: [FrameChange] = []
        if compact != current.size { steps.append(.resize(compact)) }
        steps.append(.move(target.origin))
        if compact != target.size { steps.append(.resize(target.size)) }
        return steps
    }
}

// Interpolate edges, not size and origin independently. Adjacent windows
// keep their gap and an anchored right or bottom edge never wobbles.
public struct ReflowPath {
    private let start: CGRect
    private let end: CGRect

    public init?(from start: CGRect, to end: CGRect, in area: CGRect) {
        guard !start.isEmpty, !end.isEmpty, start != end,
              area.contains(start), area.contains(end) else { return nil }
        self.start = start
        self.end = end
    }

    public func frame(_ progress: Double) -> CGRect {
        guard progress > 0 else { return start }
        guard progress < 1 else { return end }
        func edge(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
            (a + (b - a) * progress).rounded()
        }
        let x = edge(start.minX, end.minX)
        let y = edge(start.minY, end.minY)
        return CGRect(x: x, y: y, width: edge(start.maxX, end.maxX) - x,
                      height: edge(start.maxY, end.maxY) - y)
    }
}
