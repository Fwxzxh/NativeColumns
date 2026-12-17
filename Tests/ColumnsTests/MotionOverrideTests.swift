import Columns
import Testing

@Test func overrideTracksOnlyActiveAppsAcrossRetargets() {
    var state = MotionOverride<Int>()
    var writes: [Int] = []
    func update(_ apps: [Int]) {
        state.update(Set(apps), enabled: { $0 != 2 }) { id, enabled in
            writes.append(enabled ? id : -id)
            return true
        }
    }
    update([1, 1, 2])
    update([1, 2])
    update([3])
    update([])
    update([])
    #expect(writes == [-1, 1, -3, 3])
    #expect(state.suspended.isEmpty)
}

@Test func overrideRetriesFailedRestoreWithoutEnablingUnchangedApps() {
    var state = MotionOverride<Int>()
    state.update([1, 2], enabled: { _ in true }, setEnabled: { id, _ in id == 1 })
    #expect(state.suspended == [1])
    state.update([], enabled: { _ in false }, setEnabled: { _, _ in false })
    #expect(state.suspended == [1])
    state.update([], enabled: { _ in false }, setEnabled: { id, enabled in enabled && id == 1 })
    #expect(state.suspended.isEmpty)
}

@Test func pendingOverrideIsRestoredAfterRestart() {
    var state = MotionOverride(pending: [42])
    var restores = 0
    state.update([], enabled: { _ in false }) { id, enabled in
        if enabled && id == 42 { restores += 1 }
        return true
    }
    #expect(restores == 1)
    #expect(state.suspended.isEmpty)
}
