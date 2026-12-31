import Foundation

public enum Arrangement: Codable, Sendable {
    case group(UInt32, UInt32, tabs: Bool)
    case split(UInt32, left: Bool)
    case swap(UInt32, UInt32)
    case exchangeWindows(UInt32, UInt32)
    case pair(UInt32, UInt32, width: Int)
    case width(UInt32, percent: Int)
    case balance

    public var ids: [UInt32] {
        switch self {
        case let .group(a,b,_), let .swap(a,b), let .exchangeWindows(a,b), let .pair(a,b,_): [a,b]
        case let .width(a,_), let .split(a,_): [a]
        case .balance: []
        }
    }
}

extension Strip {
    // Removing a background window must not select the first tab of an unrelated column.
    public mutating func removeForTransfer(_ id: UInt32) {
        let rest = order.filter { $0 != id }
        let next = current.flatMap { rest.contains($0) ? $0 : nil }
            ?? columns.first(where: { $0.ids.contains(id) })?.ids.first(where: { $0 != id })
            ?? columns.first(where: { $0.selected != id })?.selected
        update(windows: rest, focused: next)
    }

    // Build and validate the entire edit before replacing the live layout.
    public func arranging(_ edit: Arrangement, box: CGRect, gap: CGFloat,
                          minimums: [UInt32: CGSize]) -> Strip? {
        let targets = edit.ids
        guard !columns.isEmpty, Set(targets).count == targets.count,
              targets.allSatisfy(order.contains), box.width > gap, box.height > 0 else { return nil }
        var copy = self
        func column(_ id: UInt32) -> Int { copy.columns.firstIndex { $0.ids.contains(id) }! }
        func extract(_ id: UInt32) {
            let i = column(id)
            copy.columns[i].ids.removeAll { $0 == id }
            copy.heights[id] = nil
            if copy.columns[i].ids.isEmpty { copy.columns.remove(at: i) }
            else if copy.columns[i].selected == id { copy.columns[i].selected = copy.columns[i].ids[0] }
        }
        func fits(_ ids: [UInt32], tabs: Bool) -> Bool {
            let heights = ids.map { minimums[$0]?.height ?? .infinity }
            if tabs { return (heights.max() ?? 0) + Self.tabInset <= box.height }
            return heights.reduce(0,+) + CGFloat(ids.count - 1) * gap <= box.height
        }
        switch edit {
        case let .group(id, other, tabs):
            if column(id) != column(other) {
                extract(id)
                let i = column(other)
                copy.columns[i].ids.append(id)
            }
            let i = column(other)
            guard fits(copy.columns[i].ids, tabs: tabs) else { return nil }
            copy.columns[i].tabbed = tabs
            if let current, copy.columns[i].ids.contains(current) { copy.columns[i].selected = current }
        case let .split(id, left):
            let i = column(id)
            guard copy.columns[i].ids.count > 1 else { return nil }
            extract(id)
            copy.columns.insert(Column(id), at: left ? i : i + 1)
        case let .exchangeWindows(a, b):
            let i = column(a), j = column(b)
            guard let rowA = copy.columns[i].ids.firstIndex(of: a),
                  let rowB = copy.columns[j].ids.firstIndex(of: b) else { return nil }
            copy.columns[i].ids[rowA] = b
            copy.columns[j].ids[rowB] = a
            if i != j {
                if copy.columns[i].selected == a { copy.columns[i].selected = b }
                if copy.columns[j].selected == b { copy.columns[j].selected = a }
                for index in [i, j] {
                    let group = copy.columns[index]
                    guard fits(group.ids, tabs: group.showsTabs) else { return nil }
                }
            }
        case let .swap(a,b):
            let i = column(a), j = column(b)
            guard i != j else { return nil }
            copy.columns.swapAt(i,j)
        case let .width(id, percent):
            guard (5...95).contains(percent) || percent == 100 else { return nil }
            let i = column(id)
            copy.columns[i].full = percent == 100
            if percent != 100 { copy.columns[i].width = CGFloat(percent) / 100 }
        case let .pair(a,b,width):
            guard (5...95).contains(width) else { return nil }
            let index = min(column(a), column(b))
            extract(a)
            extract(b)
            copy.columns.insert(contentsOf: [Column(a, initialWidth: width), Column(b, initialWidth: 100-width)], at: index)
        case .balance:
            guard let anchor = current ?? order.first else { return nil }
            _ = copy.navigate(.balance, from: anchor)
        }
        let ids = copy.order
        copy.update(windows: ids, focused: current)
        return copy
    }
}
