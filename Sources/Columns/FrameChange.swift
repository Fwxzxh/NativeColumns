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
