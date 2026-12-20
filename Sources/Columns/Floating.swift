import Foundation

extension Journal {
    // A hidden or minimized window is still alive. Only discard exceptions
    // for the exact process instance reported by NSWorkspace.
    public mutating func removeFloating(pid: Int32, launched: Date) -> Bool {
        let retired = exceptions?.filter { $0.pid == pid && $0.launch == launched } ?? []
        guard !retired.isEmpty else { return false }
        for record in retired { floatingLayouts?[record.id] = nil }
        exceptions?.removeAll { $0.pid == pid && $0.launch == launched }
        return true
    }

    /// Keep a separate reference layout. The ordinary Space snapshot contains only active tiles.
    public mutating func detach(_ window: SavedWindow, from layout: Strip, live: [SavedWindow]) {
        let space = window.space
        var reference = layout
        for record in exceptions ?? [] where record.space == space {
            guard let old = floatingLayouts?[record.id]?.survivingLayout(live) else { continue }
            reference.insertMissing(record.id, from: old)
        }
        let snapshot = LayoutSnapshot(reference, members: live)
        if floatingLayouts == nil { floatingLayouts = [:] }
        floatingLayouts?[window.id] = snapshot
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
        if let reference = floatingLayouts?[window.id]?.survivingLayout(live) {
            result.insertMissing(window.id, from: reference)
            result.offset = reference.offset
        }
        floatingLayouts?[window.id] = nil
        return result
    }
}

extension Strip {
    /// Prefer surviving row neighbors, then column neighbors. Preserve all intervening edits.
    mutating func insertMissing(_ id: UInt32, from source: Strip) {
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

extension Journal {
    public mutating func depart(_ window: SavedWindow, to destination: UInt64, tiled: Bool) {
        let original = original(for: window)
        forget(window)
        exceptions?.removeAll { $0.matches(window) }
        floatingLayouts?[window.id] = nil
        if tiled, let original {
            remember(SavedWindow(space:destination, id:window.id, pid:window.pid,
                                 launch:window.launch, frame:original))
        }
    }
}
