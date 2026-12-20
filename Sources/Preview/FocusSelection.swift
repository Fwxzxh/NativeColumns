import Columns

struct FocusSelection {
    private let space: UInt64
    let managed: UInt32?
    let anchor: UInt32
    let reflow: Bool
    let closed: SavedWindow?

    init?(space: UInt64, command: Command?, focused: UInt32?, ids: [UInt32],
          previous: [UInt32]?, history: SpaceFocus, live: @autoclosure () -> [SavedWindow]) {
        guard let first = ids.first else { return nil }
        self.space = space
        managed = focused.flatMap { ids.contains($0) ? $0 : nil }
        reflow = command == nil && previous.map { Set($0) != Set(ids) } == true
        if let managed {
            anchor = managed
            closed = nil
            return
        }

        // A fallback can anchor a layout, but must not authorize taking focus.
        guard command == .tile || reflow else { return nil }
        let records = live()
        closed = reflow ? history.closedFocus(in: space, previous: previous?.first, live: records) : nil
        anchor = history.preferred(in: space, live: records)?.id ?? first
    }

    // Mail can still own the key window until the final position write finishes.
    func handoffTarget(from source: SavedWindow, to destination: SavedWindow,
                       isLive: (SavedWindow) -> Bool, noClick: @autoclosure () -> Bool) -> UInt32? {
        guard managed == source.id, source.space == space, isLive(destination), noClick() else { return nil }
        return destination.id
    }
}
