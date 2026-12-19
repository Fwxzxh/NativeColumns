import Columns
import Foundation

struct ArrangementPlanner {
    struct Plan {
        let layout: Strip
        let snapshot: LayoutSnapshot
    }

    let space: SpaceInfo
    let settings: WorkspaceConfig
    let area: CGRect
    let layout: Strip?
    let journal: Journal

    func plan(_ edit: Arrangement, targets: [SavedWindow],
              inventory: [(record: SavedWindow, bundle: String)]) throws -> Plan {
        guard settings.modes[space.key] == .tiling else {
            throw AgentError("floating_space", "Activa tiling en el escritorio antes de organizar columnas.")
        }
        let records = inventory.map(\.record)
        var strip: Strip
        if space.current {
            guard let layout, edit.ids.allSatisfy(layout.order.contains),
                  targets.allSatisfy({ journal.original(for: $0) != nil }) else { throw AgentError.windowChanged }
            strip = layout
        } else {
            guard targets.allSatisfy({ target in
                journal.exceptions?.contains { $0.matches(target) } != true
            }) else { throw AgentError.windowChanged }
            // Only a live scan can admit unrelated windows into tiling.
            strip = layout ?? journal.snapshots?[space.id]?.survivingLayout(records) ?? Strip()
            strip.update(windows: strip.order + edit.ids, focused: strip.current)
        }
        var minimums: [UInt32: CGSize] = [:]
        for (record, bundle) in inventory {
            guard minimums[record.id] == nil else { throw AgentError.windowChanged }
            minimums[record.id] = AppSizeConstraints.minimum(bundle)
        }
        guard let next = strip.arranging(edit, box: settings.gaps.box(area),
                                        gap: settings.gaps.spacing, minimums: minimums) else {
            throw AgentError("invalid_layout", "Comprueba las columnas de origen y los tamaños mínimos.")
        }
        return Plan(layout: next, snapshot: LayoutSnapshot(next, members: records))
    }
}
