import Columns
import Foundation

enum ScratchpadNavigation {
    static let commands: Set<Command> = [
        .left, .right, .up, .down, .firstColumn, .lastColumn, .previous,
        .moveLeft, .moveRight, .swapLeft, .swapRight, .swapUp, .swapDown
    ]

    struct Item {
        let pid: pid_t
        let frame: CGRect
    }

    static func stacked(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = a.intersection(b)
        return !overlap.isEmpty && overlap.width * overlap.height >=
            0.65 * min(a.width * a.height, b.width * b.height)
    }

    // WindowServer uses a top-left origin. Prefer the nearest window in the
    // requested direction, penalizing diagonal travel across rows or columns.
    static func target(_ command: Command, from current: pid_t, previous: pid_t?, items: [Item]) -> pid_t? {
        guard let index = items.firstIndex(where: { $0.pid == current }) else { return nil }
        switch command {
        case .previous: return items.first { $0.pid == previous && $0.pid != current }?.pid
        case .firstColumn: return items.first?.pid
        case .lastColumn: return items.last?.pid
        case .moveLeft, .moveRight:
            let next = index + (command == .moveLeft ? -1 : 1)
            return items.indices.contains(next) ? items[next].pid : nil
        default: break
        }
        guard commands.contains(command) else { return nil }
        let horizontal = [.left, .right, .swapLeft, .swapRight].contains(command)
        let negative = [.left, .up, .swapLeft, .swapUp].contains(command)
        let origin = items[index].frame
        var best: (pid_t, CGFloat)?
        for (offset, item) in items.enumerated() where offset != index {
            let x = item.frame.midX - origin.midX
            let y = item.frame.midY - origin.midY
            let along = (horizontal ? x : y) * (negative ? -1 : 1)
            let across = abs(horizontal ? y : x)
            // Coincident windows have no spatial order. Follow their toolbar order.
            if stacked(origin, item.frame) && abs(x) < 12 {
                if horizontal && (offset < index) == negative {
                    let score = CGFloat(abs(offset - index))
                    if score < (best?.1 ?? .infinity) { best = (item.pid, score) }
                }
                continue
            }
            guard along > 0, along >= across else { continue }
            let score = along + across * 2
            if score < (best?.1 ?? .infinity) { best = (item.pid, score) }
        }
        return best?.0
    }
}
