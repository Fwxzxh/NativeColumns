import Columns
import Foundation

struct FloatingController {
    struct Change {
        let journal: Journal
        let reattachedLayout: Strip?
    }

    enum Failure: Error { case placementFailed }

    private let window: SavedWindow

    init?(current: SavedWindow, requested: SavedWindow?) {
        guard requested?.matches(current) ?? true else { return nil }
        window = current
    }

    func toggle(in layout: Strip, live: [SavedWindow], journal: Journal,
                save: (Journal) throws -> Void, place: (CGRect) -> Bool) throws -> Change {
        var updated = journal
        if journal.exceptions?.contains(where: { $0.matches(window) }) == true {
            let next = updated.reattach(window, to: layout, live: live)
            updated.remember(window)
            updated.capture(next, in: window.space)
            try save(updated)
            return Change(journal: updated, reattachedLayout: next)
        }

        updated.detach(window, from: layout, live: live)
        try save(updated)
        // Persist the exception before moving the window. Undo it if macOS rejects the move.
        if let original = journal.original(for: window), !place(original) {
            try save(journal)
            throw Failure.placementFailed
        }
        return Change(journal: updated, reattachedLayout: nil)
    }
}
