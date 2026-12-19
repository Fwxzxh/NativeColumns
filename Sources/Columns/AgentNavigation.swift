import Foundation

public enum NavigationStep: String, CaseIterable {
    case left, right, up, down, first, last, previous
    case nextTab = "next-tab", previousTab = "previous-tab"
}

extension Strip {
    public func destination(_ step: NavigationStep, from id: UInt32) -> UInt32? {
        var copy = self
        let command: Command
        switch step {
        case .left: command = .left
        case .right: command = .right
        case .up: command = .up
        case .down: command = .down
        case .first: command = .firstColumn
        case .last: command = .lastColumn
        case .previous: command = .previous
        case .nextTab, .previousTab:
            guard let group = tabGroups.first(where: { $0.ids.contains(id) }),
                  let i = group.ids.firstIndex(of: id) else { return nil }
            let n = group.ids.count
            return group.ids[(i + (step == .nextTab ? 1 : n - 1)) % n]
        }
        return copy.navigate(command, from: id)
    }

    public func window(column: Int, tab: Int?, row: Int?) -> UInt32? {
        guard column > 0, column <= columns.count else { return nil }
        let group = columns[column - 1]
        guard tab == nil || group.showsTabs, row == nil || !group.showsTabs else { return nil }
        guard let index = tab ?? row else { return group.selected }
        guard index > 0, index <= group.ids.count else { return nil }
        return group.ids[index - 1]
    }
}

public enum WindowExposure: String, Codable, Sendable {
    case full, partial, offscreen, hiddenTab, inactiveSpace, covered

    public static func measure(frame: CGRect, area: CGRect, active: Bool, hidden: Bool,
                               blockers: [CGRect]) -> (Self, CGPoint?) {
        if !active { return (.inactiveSpace, nil) }
        if hidden { return (.hiddenTab, nil) }
        let visible = frame.intersection(area)
        guard visible.width > 5, visible.height > 5 else { return (.offscreen, nil) }
        let obstacles = blockers.filter { $0.intersects(visible) }
        let state: Self = area.contains(frame) && obstacles.isEmpty ? .full : .partial
        if obstacles.contains(where: { $0.contains(visible) }) { return (.covered, nil) }
        // Conservative interior candidates. No point is better than a guess on an edge.
        for y in [0.5, 0.25, 0.75] {
            for x in [0.5, 0.25, 0.75] {
                let p = CGPoint(x: visible.minX + visible.width * x, y: visible.minY + visible.height * y)
                let box = CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
                if visible.contains(box), !obstacles.contains(where: { $0.intersects(box) }) { return (state, p) }
            }
        }
        return (state, nil)
    }
}

/// Compare the physical positions reported by WindowServer with the same
/// edge projection used by the animator, then require a quiet interval.
public struct LayoutStability {
    private var prior: [UInt32: CGRect]?
    private var priorFocus: UInt32?
    private var since: TimeInterval?
    private let minimumQuiet: TimeInterval

    public init(minimumQuiet: TimeInterval = 0.12) {
        self.minimumQuiet = minimumQuiet
    }

    public mutating func sample(at now: TimeInterval, busy: Bool, focus: UInt32?, validFocus: Bool,
                                frames: [UInt32: CGRect], targets: [UInt32: CGRect], area: CGRect) -> Bool {
        guard !busy, validFocus, targets.allSatisfy({ key, target in
            guard let actual = frames[key] else { return false }
            let goal = ColumnPath(current: actual, target: target, area: area,
                                  travel: 0, interruptedX: nil).frame(1)
            return abs(actual.minX - goal.minX) <= 1 && abs(actual.minY - goal.minY) <= 1
                && abs(actual.width - goal.width) <= 1 && abs(actual.height - goal.height) <= 1
        }) else {
            since = nil
            return false
        }
        guard let since, frames == prior, priorFocus == focus else {
            self.since = now
            prior = frames
            priorFocus = focus
            return false
        }
        return now - since >= minimumQuiet
    }
}
