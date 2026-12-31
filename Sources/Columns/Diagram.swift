import Foundation

public struct DiagramCell: Equatable, Identifiable, Sendable {
    public let id: UInt32
    public let rect: CGRect
    public let tabs: [UInt32]
}

public struct Diagram: Equatable, Sendable {
    struct Stack: Equatable, Sendable {
        let ids: [UInt32]
        let width: CGFloat
        let heights: [CGFloat]
        let selection: UInt32?
        var tabbed: Bool { selection != nil }
        let visible: Range<CGFloat>?
    }
    let screenAspect: CGFloat
    let stacks: [Stack]
    public func tabMode(for id: UInt32) -> Bool? {
        stacks.first { $0.ids.count > 1 && $0.ids.contains(id) }?.tabbed
    }
    public func tabPosition(for id: UInt32) -> (index: Int, count: Int)? {
        guard let stack = stacks.first(where: { $0.tabbed && $0.ids.contains(id) }),
              let index = stack.ids.firstIndex(of: id) else { return nil }
        return (index + 1, stack.ids.count)
    }
    public var count: Int { stacks.count }
    public var ids: [UInt32] { stacks.flatMap(\.ids) }

    // Only pin cells that would be too small. Leave all other ratios intact.
    private func edges(_ weights: [CGFloat], length: CGFloat, minimum: CGFloat) -> [CGFloat] {
        guard !weights.isEmpty else { return [0] }
        let floor = min(minimum, length / CGFloat(weights.count))
        var lengths = Array(repeating: floor, count: weights.count)
        var pending = Array(weights.indices)
        var space = length
        var total = weights.reduce(0, +)
        while let smallest = pending.min(by: { weights[$0] < weights[$1] }), total > 0 {
            if space * weights[smallest] / total >= floor {
                for i in pending { lengths[i] = space * weights[i] / total }
                break
            }
            space -= floor
            total -= weights[smallest]
            pending.removeAll { $0 == smallest }
        }
        var result: [CGFloat] = [0]
        for value in lengths { result.append(result.last! + value) }
        result[weights.count] = length
        return result
    }

    private func around(_ index: Int?, count: Int, limit: Int) -> Range<Int> {
        let start = max(0, min((index ?? 0) - limit / 2, count - limit))
        return start..<min(start + limit, count)
    }

    private var aspect: CGFloat {
        screenAspect * stacks.reduce(0) { $0 + $1.width }
    }

    public var previewWidth: CGFloat { min(368, max(300, (160 * aspect).rounded())) }

    public var previewSize: CGSize {
        let width = max(previewWidth, CGFloat(64 * count))
        let height = min(178, max(132, (width / max(1, aspect)).rounded()))
        let rows = stacks.map { $0.tabbed ? 1 : $0.ids.count }.max() ?? 0
        return CGSize(width: width, height: max(height, CGFloat(36 * rows)))
    }

    public static let maxBarWidth: CGFloat = 46

    public var barWidth: CGFloat {
        min(Self.maxBarWidth, max(24, CGFloat(count) * 8, (16 * aspect).rounded()))
    }

    // Scrolling changes the viewport marker, but not the layout.
    public func sameLayout(as other: Diagram) -> Bool {
        count == other.count && zip(stacks, other.stacks).allSatisfy {
            $0.tabbed == $1.tabbed && $0.ids == $1.ids && $0.width == $1.width && $0.heights == $1.heights
        }
    }

    public func cells(size: CGSize, compact: Bool, focus: UInt32?) -> [DiagramCell] {
        guard size.width > 0, size.height > 0 else { return [] }
        let selected = stacks.firstIndex { stack in focus.map(stack.ids.contains) ?? false }
        let limit = size.width <= 22 ? 3 : 8
        let visible = compact ? around(selected, count: count, limit: limit) : stacks.indices
        let xs = edges(
            stacks[visible].map(\.width), length: size.width, minimum: compact ? min(6, size.width / 4) : 42)
        var output: [DiagramCell] = []
        for (x, index) in visible.enumerated() {
            let stack = stacks[index]
            let row = focus.flatMap { stack.ids.firstIndex(of: $0) }
            if let selection = stack.selection {
                let active = row.map { stack.ids[$0] } ?? selection
                let rect = CGRect(x: xs[x], y: 0, width: xs[x + 1] - xs[x], height: size.height)
                output.append(DiagramCell(id: active, rect: rect, tabs: stack.ids))
                continue
            }
            let rows = compact ? around(row, count: stack.ids.count, limit: 3) : stack.ids.indices
            let ys = edges(Array(stack.heights[rows]), length: size.height, minimum: compact ? 4.5 : 26)
            for (y, i) in rows.enumerated() {
                output.append(
                    DiagramCell(
                        id: stack.ids[i],
                        rect: CGRect(x: xs[x], y: ys[y], width: xs[x + 1] - xs[x], height: ys[y + 1] - ys[y]), tabs: []))
            }
        }
        return output
    }

    // Project the visible part of each logical column onto the same cells as the drawing.
    public func viewport(in cells: [DiagramCell]) -> Range<CGFloat>? {
        guard stacks.contains(where: { $0.visible != (0..<1) }) else { return nil }
        let byID = Dictionary(uniqueKeysWithValues: cells.map { ($0.id, $0.rect) })
        var start = CGFloat.infinity
        var end = -CGFloat.infinity
        for stack in stacks {
            guard let fraction = stack.visible, let rect = stack.ids.lazy.compactMap({ byID[$0] }).first else {
                continue
            }
            start = min(start, rect.minX + fraction.lowerBound * rect.width)
            end = max(end, rect.minX + fraction.upperBound * rect.width)
        }
        guard end > start else { return nil }
        return start..<end
    }
}

extension Strip {
    public func diagram(frames: [UInt32: CGRect] = [:], viewport: CGRect? = nil) -> Diagram {
        let reference = viewport?.width ?? frames.values.map(\.width).max() ?? 1
        let aspect = viewport.flatMap { $0.height > 0 && $0.width > 0 ? $0.width / $0.height : nil }
        return Diagram(
            screenAspect: aspect ?? 16.0 / 9,
            stacks: columns.map { column in
                let frame = column.ids.lazy.compactMap { frames[$0] }.first
                let measured = column.ids.compactMap { frames[$0]?.height }
                let weights = column.ids.map { heights[$0] ?? 1 / CGFloat(column.ids.count) }
                let fallback: CGFloat = column.full || columns.count == 1 ? 1 : column.width
                let width = frame.map { $0.width / max(1, reference) } ?? fallback
                var portion: Range<CGFloat>? = 0..<1
                if let viewport, let frame, frame.width > 0 {
                    let from = max(0, (viewport.minX - frame.minX) / frame.width)
                    let to = min(1, (viewport.maxX - frame.minX) / frame.width)
                    portion = from < to ? from..<to : nil
                }
                return Diagram.Stack(
                    ids: column.ids, width: width,
                    heights: measured.count == column.ids.count ? measured : weights,
                    selection: column.showsTabs ? column.selected : nil, visible: portion)
            })
    }
}
