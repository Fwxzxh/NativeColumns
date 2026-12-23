import Foundation

public enum Command: UInt32, CaseIterable, Sendable {
    case tile = 1, left, right, swapLeft, swapRight, restore, quit, settings
    case up, down, swapUp, swapDown, groupLeft, groupRight, previous, firstColumn, lastColumn
    case smaller, larger, shrink, grow, balance, fullWidth, shorter, taller, resetHeight
    case moveLeft, moveRight, toggleLayout, toggleFloating, toggleTabs, navigator, scratchpad, scratchpadAssign, scratchpadNext, scratchpadArrange
}

public struct Strip: Codable {
    struct Column: Codable {
        var ids: [UInt32]
        var selected: UInt32
        var width: CGFloat = 0.5
        var full = false
        // Optional so journals written before 0.23 still decode.
        var tabbed: Bool?
        var showsTabs: Bool { tabbed == true && ids.count > 1 }
        init(_ id: UInt32, initialWidth: Int? = nil) {
            ids = [id]
            selected = id
            if let initialWidth { width = CGFloat(initialWidth) / 100 }
        }
    }
    public internal(set) var offset: CGFloat = 0
    var columns: [Column] = []
    var heights: [UInt32: CGFloat] = [:]
    public private(set) var current: UInt32?
    private var previous: UInt32?
    public private(set) var first = 0
    public init() {}
    public var order: [UInt32] { columns.flatMap(\.ids) }
    public var visible: [UInt32] { columns.dropFirst(first).prefix(2).flatMap(\.ids) }

    public struct ColumnInfo: Encodable, Equatable {
        public let ids: [UInt32]
        public let selected: UInt32
        let width: CGFloat
        public let full, tabbed: Bool
    }

    public var columnInfo: [ColumnInfo] {
        columns.map { ColumnInfo(ids: $0.ids, selected: $0.selected, width: $0.width,
                                 full: $0.full, tabbed: $0.showsTabs) }
    }

    public static let tabInset: CGFloat = 40
    public var tabGroups: [(ids: [UInt32], selected: UInt32)] {
        columns.filter(\.showsTabs).map { ($0.ids, $0.selected) }
    }

    private mutating func select(_ id: UInt32) {
        guard let i = columns.firstIndex(where: { $0.ids.contains(id) }) else { return }
        if id != current { previous = current; current = id }
        columns[i].selected = id
        first = min(i, max(first, i - 1))
        first = min(first, max(0, columns.count - 2))
    }

    // Keep the current column as the anchor even when the new window already has AX focus.
    public mutating func insertOpening(_ id: UInt32, initialWidth: Int? = nil) {
        guard !order.contains(id), let current,
              let index = columns.firstIndex(where: { $0.ids.contains(current) }) else { return }
        columns.insert(Column(id, initialWidth: initialWidth), at: index + 1)
    }

    public mutating func update(windows: [UInt32], focused: UInt32?, initialWidths: [UInt32: Int] = [:]) {
        let anchor = columns.indices.contains(first) ? columns[first].selected : nil
        let incoming = Set(windows)
        var replacement: UInt32?
        for i in columns.indices {
            let selected = columns[i].selected
            let position = columns[i].ids.firstIndex(of: selected) ?? 0
            let wasTabbed = columns[i].showsTabs
            columns[i].ids.removeAll { !incoming.contains($0) }
            if !incoming.contains(selected), !columns[i].ids.isEmpty {
                // Prefer the adjacent tab, retaining the previous one at the end.
                let index = wasTabbed ? min(position, columns[i].ids.count - 1) : 0
                columns[i].selected = columns[i].ids[index]
                if wasTabbed && current == selected { replacement = columns[i].selected }
            }
        }
        columns.removeAll { $0.ids.isEmpty }
        heights = heights.filter { incoming.contains($0.key) }
        var known = Set(order)
        for id in windows where known.insert(id).inserted { columns.append(Column(id, initialWidth: initialWidths[id])) }
        if let anchor, let index = columns.firstIndex(where: { $0.ids.contains(anchor) }) { first = index }
        first = min(first, max(0, columns.count - 2))
        if let current, !incoming.contains(current) { self.current = nil }
        if let previous, !incoming.contains(previous) { self.previous = nil }
        if let focused, incoming.contains(focused) { select(focused) }
        else if let replacement { select(replacement) }
    }

    public mutating func navigate(_ command: Command, from focus: UInt32,
                                  area: CGRect? = nil, minimums: [UInt32: CGSize] = [:],
                                  gap: CGFloat = 12) -> UInt32? {
        guard let i = columns.firstIndex(where: { $0.ids.contains(focus) }),
              let row = columns[i].ids.firstIndex(of: focus) else { return nil }
        select(focus)
        var next = focus
        switch command {
        case .previous:
            guard let previous, order.contains(previous) else { return nil }
            next = previous
        case .firstColumn: next = columns[0].selected
        case .lastColumn: next = columns[columns.count - 1].selected
        case .left, .right, .swapLeft, .swapRight:
            let j = i + ((command == .left || command == .swapLeft) ? -1 : 1)
            guard columns.indices.contains(j) else { return nil }
            if command == .left || command == .right { next = columns[j].selected }
            else { columns.swapAt(i, j) }
        case .up, .down, .swapUp, .swapDown:
            let j = row + ((command == .up || command == .swapUp) ? -1 : 1)
            guard columns[i].ids.indices.contains(j) else { return nil }
            if command == .up || command == .down { next = columns[i].ids[j] }
            else { columns[i].ids.swapAt(row, j) }
        case .moveLeft, .moveRight, .groupLeft, .groupRight:
            let left = command == .groupLeft || command == .moveLeft
            if columns[i].ids.count == 1 {
                let j = i + (left ? -1 : 1)
                guard columns.indices.contains(j) else { return nil }
                if let area {
                    let rows = columns[j].ids + [focus]
                    let required = rows.reduce(CGFloat(rows.count + 1) * gap) {
                        $0 + (minimums[$1]?.height ?? .infinity)
                    }
                    if columns[j].tabbed == true {
                        guard rows.allSatisfy({ (minimums[$0]?.height ?? .infinity) + Self.tabInset + 2 * gap <= area.height })
                        else { return nil }
                    } else if required > area.height {
                        // Preserve every row when the neighboring stack is already full.
                        guard command == .moveLeft || command == .moveRight else { return nil }
                        columns.swapAt(i, j)
                        select(focus)
                        return focus
                    }
                }
                columns[j].ids.append(focus)
                columns.remove(at: i)
            } else {
                columns[i].ids.remove(at: row)
                columns[i].selected = columns[i].ids[min(row, columns[i].ids.count - 1)]
                columns.insert(Column(focus), at: left ? i : i + 1)
            }
            heights[focus] = nil
        case .toggleTabs:
            guard columns[i].ids.count > 1 else { return nil }
            if !columns[i].showsTabs, let area {
                guard columns[i].ids.allSatisfy({
                    (minimums[$0]?.height ?? .infinity) + Self.tabInset + 2 * gap <= area.height
                }) else { return nil }
            }
            columns[i].tabbed = !columns[i].showsTabs
        case .fullWidth: columns[i].full.toggle()
        case .balance:
            heights.removeAll()
            for k in columns.indices { columns[k].width = 0.5; columns[k].full = false }
        case .shrink, .grow, .smaller, .larger:
            let presets: [CGFloat] = [1/3, 0.5, 2/3]
            let old = columns[i].width
            let width: CGFloat
            switch command {
            case .smaller: width = presets.last { $0 < old - 0.001 } ?? 2/3
            case .larger: width = presets.first { $0 > old + 0.001 } ?? 1/3
            default: width = min(0.95, max(0.05, old + (command == .grow ? 0.05 : -0.05)))
            }
            columns[i].full = false
            columns[i].width = width

        case .shorter, .taller, .resetHeight:
            let ids = columns[i].ids
            guard ids.count > 1, !columns[i].showsTabs else { return nil }
            let equal = 1 / CGFloat(ids.count)
            if command == .resetHeight { for id in ids { heights[id] = nil } }
            else {
                let share = min(0.95, max(0.05, (heights[focus] ?? equal) + (command == .taller ? 0.05 : -0.05)))
                for id in ids { heights[id] = id == focus ? share : (1 - share) / CGFloat(ids.count - 1) }
            }
        default: return nil
        }
        select(next)
        return next
    }
}
