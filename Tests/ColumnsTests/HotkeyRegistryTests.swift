import Columns
import Testing
@testable import Preview

@MainActor @Test func commandRegistrationSkipsReservedAndRetriesBusyKeys() {
    var attempts = 0
    var released = 0
    let registry = HotkeyRegistry { _, _ in
        attempts += 1
        guard attempts > 1 else { return nil }
        return { released += 1 }
    }
    let bindings = Array(Shortcut.navigation.prefix(2))
    let failed = registry.register(bindings, reserved: [bindings[0].chord])
    #expect(failed == [.left, .right])
    #expect(attempts == 1)
    #expect(registry.register(bindings, reserved: []).isEmpty)
    #expect(registry.register(bindings, reserved: []).isEmpty)
    #expect(attempts == 3)
    registry.unregister(.left)
    registry.unregister(.left)
    #expect(released == 1)
    #expect(registry.count == 1)
    #expect(registry.contains(.right))
    registry.unregister(.right)
}

@MainActor @Test func transferReservationsFollowConflictsAndPermissions() throws {
    var active = 0
    let registry = HotkeyRegistry { _, _ in
        active += 1
        return { active -= 1 }
    }
    let target = try #require(SpaceTarget.allCases.first)
    #expect(registry.checkSendKeys(reserved: []) == SpaceTarget.allCases.count)
    #expect(active == 0)
    _ = registry.updateSendKeys(enabled: [target], reserved: [])
    _ = registry.updateSendKeys(enabled: [target], reserved: [])
    #expect(active == 1)
    #expect(registry.canSend(target))
    let busy = registry.updateSendKeys(enabled: [target], reserved: [target.proposed])
    #expect(busy.contains(target))
    #expect(!registry.canSend(target))
    #expect(active == 0)
    _ = registry.updateSendKeys(enabled: [target], reserved: [])
    _ = registry.updateSendKeys(enabled: [], reserved: [])
    #expect(active == 0)
}
