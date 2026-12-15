import Foundation

extension Journal {
    /// Keep a separate reference layout. The ordinary Space snapshot contains only active tiles.
    public mutating func detach(_ window: SavedWindow, from layout: Strip, live: [SavedWindow]) {
        let space = window.space
        var reference = layout
        let old = floatingLayouts?[space]?.recall(live)
        if let old {
            for id in old.order where exceptions?.contains(where: { $0.id == id && $0.space == space }) == true {
                reference.insertMissing(id, from: old)
            }
        }
        let snapshot = LayoutSnapshot(reference, members: live)
        if floatingLayouts == nil { floatingLayouts = [:] }
        floatingLayouts?[space] = snapshot
        var records = exceptions ?? []
        records.removeAll { $0.id == window.id }
        records.append(window)
        exceptions = records
        forget(window)
    }

    public mutating func reattach(_ window: SavedWindow, to layout: Strip, live: [SavedWindow]) -> Strip {
        guard exceptions?.contains(where: { $0.matches(window) }) == true else { return layout }
        exceptions?.removeAll { $0.matches(window) }
        var result = layout
        let space = window.space
        if let reference = floatingLayouts?[space]?.recall(live) {
            result.insertMissing(window.id, from: reference)
            result.offset = reference.offset
        }
        if exceptions?.contains(where: { $0.space == space }) != true { floatingLayouts?[space] = nil }
        return result
    }
}

extension Strip {
    /// Prefer surviving row neighbors, then column neighbors. Preserve all intervening edits.
    fileprivate mutating func insertMissing(_ id: UInt32, from source: Strip) {
        guard !order.contains(id),
              let index = source.columns.firstIndex(where: { $0.ids.contains(id) }),
              let row = source.columns[index].ids.firstIndex(of: id) else { return }
        let original = source.columns[index]
        let before = original.ids[..<row].reversed()
        let after = original.ids[(row + 1)...]
        for neighbor in Array(before) + after {
            guard let column = columns.firstIndex(where: { $0.ids.contains(neighbor) }),
                  let anchor = columns[column].ids.firstIndex(of: neighbor) else { continue }
            columns[column].ids.insert(id, at: anchor + (before.contains(neighbor) ? 1 : 0))
            heights[id] = source.heights[id]
            return
        }
        var solo = original
        solo.ids = [id]
        solo.selected = id
        let left = source.columns[..<index].reversed().flatMap(\.ids)
        let right = source.columns[(index + 1)...].flatMap(\.ids)
        var position = min(index, columns.count)
        for neighbor in left + right {
            if let anchor = columns.firstIndex(where: { $0.ids.contains(neighbor) }) {
                position = anchor + (left.contains(neighbor) ? 1 : 0)
                break
            }
        }
        columns.insert(solo, at: position)
        heights[id] = source.heights[id]
    }
}
