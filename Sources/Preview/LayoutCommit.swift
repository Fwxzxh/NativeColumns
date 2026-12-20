import Columns

struct LayoutCommit<Handle> {
    let plan: LayoutPlanner.Plan
    let inventory: WindowDiscovery<Handle>.Inventory
    let participants: [Handle]
    let selected: Handle

    init?(plan: LayoutPlanner.Plan, inventory: WindowDiscovery<Handle>.Inventory, id: (Handle) -> UInt32) {
        let participants = inventory.windows.filter { plan.frames[id($0)] != nil }
        guard let selected = participants.first(where: { id($0) == plan.focus }) else { return nil }
        self.plan = plan
        self.inventory = inventory
        self.participants = participants
        self.selected = selected
    }

    var cacheable: Bool {
        !inventory.pending && participants.count == inventory.windows.count
    }

    // Placement can start synchronously. Back up both edges of the strip and publish before moving either.
    func apply(journal: Journal, record: (Handle) -> SavedWindow, save: (Journal) throws -> Void,
               publish: (Journal) -> Void, present: () -> Void) rethrows {
        var updated = journal
        for window in participants { updated.remember(record(window)) }
        if updated.entries != journal.entries { try save(updated) }
        publish(updated)
        present()
    }
}
