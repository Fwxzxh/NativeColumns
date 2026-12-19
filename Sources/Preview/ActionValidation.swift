import AppKit
import Columns

extension AgentError {
    static let windowChanged = AgentError("window_changed", "La ventana no está disponible. Consulta windows list.")
}

extension WindowAction {
    enum Eligibility {
        case allowed, unavailableAX, rejected
    }

    @MainActor
    func validatedTargets(in inventory: [(NSRunningApplication, SavedWindow)], on desktop: Desktop,
                          activeID: UInt64) throws -> [UInt32: (NSRunningApplication, SavedWindow)] {
        try validate(inventory, inspect: { app, record in
            guard !app.isTerminated else { return .rejected }
            guard let ax = Window.elements(record.pid)[record.id] else { return .unavailableAX }
            let decision = Window.decision(app, ax, layer: 0, area: desktop.area, size: record.frame.size, id: record.id)
            guard decision.mode == .tiled || decision.mode == .floating else { return .rejected }
            if case .move = operation {
                guard attribute(ax, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
                      attribute(ax, kAXModalAttribute) as? Bool != true else { return .rejected }
            }
            return .allowed
        }, stillActive: { Desktop.currentID() == activeID }, contains: desktop.contains)
    }

    func validate<Owner>(_ inventory: [(Owner, SavedWindow)], inspect: (Owner, SavedWindow) -> Eligibility,
                         stillActive: () -> Bool, contains: (UInt32) -> Bool) throws -> [UInt32: (Owner, SavedWindow)] {
        let ids = operation.ids
        guard Set(ids).count == ids.count, targets.count == ids.count else { throw AgentError.usage }
        var validated: [UInt32: (Owner, SavedWindow)] = [:]
        for id in ids {
            guard let original = targets.first(where: { $0.id == id }), original.space == space,
                  let (owner, record) = inventory.first(where: { $0.1.matches(original) }) else {
                throw AgentError.windowChanged
            }
            switch inspect(owner, record) {
            case .allowed: break
            case .unavailableAX where !current: break
            default: throw AgentError.windowChanged
            }
            validated[id] = (owner, record)
        }
        // AX queries can outlast a Space change. Recheck membership after the last query.
        guard stillActive(), ids.allSatisfy(contains) else { throw AgentError.changed }
        return validated
    }
}
