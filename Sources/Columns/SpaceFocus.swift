// Remember actual managed windows, not the transient frontmost overlay.
// A window number alone can be recycled after a process restarts.
public struct SpaceFocus {
    private var history: [UInt64: [SavedWindow]] = [:]

    public init() {}

    public mutating func remember(_ window: SavedWindow) {
        var recent = history[window.space] ?? []
        recent.removeAll { $0.id == window.id }
        recent.insert(window, at: 0)
        history[window.space] = Array(recent.prefix(32))
    }

    public mutating func clear(_ space: UInt64) {
        history[space] = nil
    }

    public func preferred(in space: UInt64, live: [SavedWindow]) -> SavedWindow? {
        for saved in history[space] ?? [] {
            if let match = live.first(where: { saved.matches($0) }) { return match }
        }
        return nil
    }

    public func closedFocus(in space: UInt64, previous: UInt32?, live: [SavedWindow]) -> SavedWindow? {
        guard let last = history[space]?.first, last.id == previous,
              !live.contains(where: { $0.id == last.id }),
              live.contains(where: { $0.space == space }) else { return nil }
        return last
    }

    public func recovery(in space: UInt64, live: [SavedWindow], focused: UInt32?,
                         visible: Set<UInt32>) -> SavedWindow? {
        // A live floating window, dialog or PiP is a valid focus owner too.
        if let focused, visible.contains(focused) { return nil }
        guard let target = preferred(in: space, live: live), visible.contains(target.id) else { return nil }
        return target
    }
}
