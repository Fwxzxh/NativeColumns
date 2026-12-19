import AppKit
import Columns

extension AgentCLI {
    struct ReadyWindow: Encodable {
        let status = "ready"
        let spaceNumber: Int
        let id: UInt32
        let app, bundle: String
        let visibility: WindowExposure
        let frame: LayoutState.Report.Frame
        let visiblePoint: Entry.Point
    }

    static func verifiedWindow(_ expected: SavedWindow, on space: SpaceInfo,
                               settledFrame: CGRect?) throws -> ReadyWindow {
        // Rebuild the stack after activation. No pre-animation coordinates are reused.
        let data = try index(space)
        guard let record = data.records[expected.id], expected.matches(record),
              record.frame == settledFrame,
              let entry = data.reports.first?.windows.first(where: { $0.id == expected.id }),
              entry.focused, entry.tab == nil || entry.selected == true else { throw AgentError.changed }
        guard entry.visibility == .full || entry.visibility == .partial,
              let point = entry.visiblePoint else {
            throw AgentError("window_not_visible", "No se encontró una región visible estable. Consulta overview.")
        }
        let hit = Window.windowAtPoint(CGPoint(x: point.x, y: point.y))
        guard hit == expected.id else {
            throw AgentError("point_unconfirmed", "Accesibilidad no confirmó la ventana en el punto visible.")
        }
        let live = try LayoutPort.current()
        guard live.space == space.id, live.busy == false, live.animating == false,
              SpaceInfo.list().contains(space), Window.focusedID() == record.id,
              let desktop = Desktop.current(), desktop.id == space.id,
              try Window.inventory(desktop).contains(where: { $0.1 == record }) else {
            throw AgentError.changed
        }
        return ReadyWindow(spaceNumber: space.number, id: record.id, app: entry.app, bundle: entry.bundle,
                           visibility: entry.visibility, frame: entry.frame, visiblePoint: point)
    }
}
