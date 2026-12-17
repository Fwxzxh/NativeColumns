// Remember actual managed windows, not the transient frontmost overlay.
// A window number alone can be recycled after a process restarts.
public struct SpaceFocus {
    private var last: [UInt64: SavedWindow] = [:]

    public init() {}

    public mutating func remember(_ window: SavedWindow) {
        last[window.space] = window
    }

    public mutating func clear(_ space: UInt64) {
        last[space] = nil
    }

    public func preferred(in space: UInt64, live: [SavedWindow]) -> SavedWindow? {
        guard let saved = last[space] else { return nil }
        return live.first { saved.matches($0) }
    }

    public func recovery(in space: UInt64, live: [SavedWindow], focused: UInt32?,
                         visible: Set<UInt32>) -> SavedWindow? {
        // A live floating window, dialog or PiP is a valid focus owner too.
        if let focused, visible.contains(focused) { return nil }
        guard let target = preferred(in: space, live: live), visible.contains(target.id) else { return nil }
        return target
    }
}
