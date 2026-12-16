import Foundation

public struct DiagramCell: Equatable, Identifiable, Sendable {
    public let id: UInt32
    public let rect: CGRect
}

public struct Diagram: Equatable, Sendable {
    struct Stack: Equatable, Sendable {
        let ids: [UInt32]
        let width: CGFloat
        let heights: [CGFloat]
    }
    let stacks: [Stack]
    public var count: Int { stacks.count }
    public var ids: [UInt32] { stacks.flatMap(\.ids) }

    // Reserve a minimum hit area first, then distribute the remaining space by weight.
    private func edges(_ weights: [CGFloat], length: CGFloat, minimum: CGFloat) -> [CGFloat] {
        let sum = weights.reduce(0, +)
        var edges: [CGFloat] = [0]
        guard !weights.isEmpty, sum > 0 else { return edges }
        let floor = min(minimum, length / CGFloat(weights.count))
        let remaining = length - floor * CGFloat(weights.count)
        for value in weights { edges.append(edges.last! + floor + remaining * value / sum) }
        edges[weights.count] = length
        return edges
    }

    private func around(_ index: Int?, count: Int) -> Range<Int> {
        let start = max(0, min((index ?? 0) - 1, count - 3))
        return start..<min(start + 3, count)
    }

    public var previewSize: CGSize {
        CGSize(width: max(296, 70 * count), height: max(132, 36 * (stacks.map { $0.ids.count }.max() ?? 0)))
    }

    public func cells(size: CGSize, compact: Bool, focus: UInt32?) -> [DiagramCell] {
        guard size.width > 0, size.height > 0 else { return [] }
        let selected = stacks.firstIndex { stack in focus.map(stack.ids.contains) ?? false }
        let visible = compact ? around(selected, count: count) : stacks.indices
        let xs = edges(stacks[visible].map(\.width), length: size.width, minimum: compact ? 3 : 38)
        var output: [DiagramCell] = []
        for (x, index) in visible.enumerated() {
            let stack = stacks[index]
            let row = focus.flatMap { stack.ids.firstIndex(of: $0) }
            let rows = compact ? around(row, count: stack.ids.count) : stack.ids.indices
            let ys = edges(Array(stack.heights[rows]), length: size.height, minimum: compact ? 3 : 25)
            for (y, i) in rows.enumerated() {
                output.append(
                    DiagramCell(
                        id: stack.ids[i],
                        rect: CGRect(x: xs[x], y: ys[y], width: xs[x + 1] - xs[x], height: ys[y + 1] - ys[y])))
            }
        }
        return output
    }
}

extension Strip {
    public func diagram(frames: [UInt32: CGRect] = [:]) -> Diagram {
        Diagram(
            stacks: columns.map { column in
                let width = column.ids.compactMap { frames[$0]?.width }.first
                let measured = column.ids.compactMap { frames[$0]?.height }
                let weights = column.ids.map { heights[$0] ?? 1 / CGFloat(column.ids.count) }
                return Diagram.Stack(
                    ids: column.ids, width: width ?? (column.full ? 1 : column.width),
                    heights: measured.count == column.ids.count ? measured : weights)
            })
    }
}
