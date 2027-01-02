import Columns
import Testing
@testable import Preview

@MainActor @Test func commandRegistrationSkipsReservedAndRetriesBusyKeys() {
    var attempts = 0
    var released = 0
    let registry = HotkeyRegistry { _, _ in
        attempts += 1
        guard attempts > 1 else { return nil }
        return { released += 1; return true }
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
        return { active -= 1; return true }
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

@MainActor @Test func replacementKeepsOldShortcutOnFailureAndProbesInactiveCommands() throws {
    var active = Set<KeyChord>()
    var failRelease = false
    let registry = HotkeyRegistry { chord, _ in
        guard active.insert(chord).inserted else { return nil }
        return {
            if failRelease && chord == Shortcut.navigation[0].chord { return false }
            return active.remove(chord) != nil
        }
    }
    let old = Shortcut.navigation[0]
    let replacement = try Shortcut(command: old.command, binding: "alt+h")
    try registry.replace(replacement)
    #expect(active.isEmpty)
    #expect(registry.register([old], reserved: []).isEmpty)
    #expect(throws: AgentError.self) { try registry.replace(old) }
    failRelease = true
    #expect(throws: AgentError.self) { try registry.replace(replacement) }
    #expect(active == [old.chord])
    failRelease = false
    try registry.replace(replacement)
    #expect(active == [replacement.chord])
    registry.unregister(old.command)
    #expect(active.isEmpty)
}

@MainActor @Test func navigationBurstDoesNotRetryBusyShortcutsUntilRefresh() throws {
    let busy = try #require(Shortcut.navigation.first { $0.command == .right })
    var occupied = true
    var reservations = 0
    var resolutions = 0
    var releases = 0
    let registry = HotkeyRegistry { chord, _ in
        reservations += 1
        if occupied && chord == busy.chord { return nil }
        return { releases += 1; return true }
    }
    func update(_ enabled: Bool, refresh: Bool = false) -> Set<Command>? {
        registry.updateNavigation(enabled, refresh: refresh, reserved: []) { key in
            resolutions += 1
            return key
        }
    }
    #expect(update(true) == [.right])
    #expect(registry.needsNavigationRetry)
    let count = Shortcut.navigation.count
    for _ in 0..<60 { #expect(update(true) == nil) }
    #expect(reservations == count)
    #expect(resolutions == count)
    occupied = false
    #expect(update(true, refresh: true) == [])
    #expect(reservations == count + 1)
    #expect(resolutions == count + 1)
    #expect(registry.contains(.right))
    #expect(!registry.needsNavigationRetry)
    #expect(update(false) == [])
    #expect(update(false) == nil)
    #expect(releases == count)
    #expect(registry.count == 0)
}

@MainActor @Test func navigationRecoversWhenAllShortcutsWereUnavailable() {
    var occupied = true
    let registry = HotkeyRegistry { _, _ in
        guard !occupied else { return nil }
        return { true }
    }
    let all = Set(Shortcut.navigation.map(\.command))
    let first = registry.updateNavigation(true, reserved: [], resolve: { $0 })
    #expect(first == all)
    #expect(registry.navigationEnabled && registry.needsNavigationRetry)
    #expect(registry.count == 0)
    occupied = false
    let recovered = registry.updateNavigation(true, refresh: true, reserved: [], resolve: { $0 })
    #expect(recovered == [])
    #expect(registry.count == all.count)
    #expect(!registry.needsNavigationRetry)
    _ = registry.updateNavigation(false, reserved: [], resolve: { $0 })
    occupied = true
    _ = registry.updateNavigation(true, reserved: [], resolve: { $0 })
    _ = registry.updateNavigation(false, reserved: [], resolve: { $0 })
    #expect(!registry.navigationEnabled && !registry.needsNavigationRetry)
}

@MainActor @Test func systemReservedOverrideWaitsForKeyboardChange() throws {
    let override = try Shortcut(command: .left, binding: "alt+h")
    let registry = HotkeyRegistry { _, _ in { true } }
    func resolve(_ key: Shortcut) -> Shortcut { key.command == .left ? override : key }
    let blocked = registry.updateNavigation(true, reserved: [override.chord], resolve: resolve)
    #expect(blocked == [.left])
    #expect(!registry.needsNavigationRetry)
    #expect(!registry.contains(.left))
    let available = registry.updateNavigation(true, refresh: true, reserved: [], resolve: resolve)
    #expect(available == [])
    #expect(registry.contains(.left))
}

@MainActor @Test func spaceTransitionKeepsOnlyArrowsAndRestoresScope() {
    let registry = HotkeyRegistry { _, _ in { true } }
    _ = registry.updateNavigation(true, reserved: []) { $0 }
    registry.beginTransition(reserved: []) { $0 }
    #expect(registry.count == 2 && registry.contains(.left) && registry.contains(.right))
    _ = registry.updateNavigation(true, reserved: []) { $0 }
    #expect(registry.count == Shortcut.navigation.count)
    registry.beginTransition(reserved: []) { $0 }
    _ = registry.updateNavigation(false, reserved: []) { $0 }
    #expect(registry.count == 0)
    registry.beginTransition(reserved: [Shortcut.navigation[0].chord]) { $0 }
    #expect(registry.count == 1 && !registry.contains(.left))
    _ = registry.updateNavigation(false, reserved: []) { $0 }
    #expect(registry.count == 0)
}
