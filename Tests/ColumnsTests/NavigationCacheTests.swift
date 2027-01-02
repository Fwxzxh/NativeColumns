import Foundation
import Testing
@testable import Preview

@MainActor private struct NavigationFixture {
    let desktop = Desktop(id: 1, area: CGRect(x: 0, y: 0, width: 1200, height: 800))
    var cache = NavigationCache<UInt32>()

    init() {
        cache.store(on: desktop, windows: [1, 2], frames: [1: desktop.area], complete: true, now: 10)
    }
}

@MainActor @Test func navigationRefreshKeepsOriginalDeadlineAndUsesLiveOrder() {
    let fixture = NavigationFixture()
    let desktop = fixture.desktop
    var cache = fixture.cache
    let live = cache.lookup(on: desktop, navigating: true, now: 11) { ids, _ in Array(ids.reversed()) }
    #expect(live == [2, 1])
    #expect(cache.frames == [1: desktop.area])
    cache.store(on: desktop, windows: [2, 1], frames: [2: desktop.area], complete: true, now: 11)
    #expect(cache.frames == [2: desktop.area])
    let expired = cache.lookup(on: desktop, navigating: true, now: 11.5) { _, _ in
        Issue.record("Expired entries must not query WindowServer")
        return []
    }
    #expect(expired == nil)
    #expect(cache.frames == nil)
}

@MainActor @Test func navigationBypassesRefreshOutsideCurrentDesktopOrArrowCommands() {
    let fixture = NavigationFixture()
    let other = Desktop(id: 2, area: fixture.desktop.area)
    let resized = Desktop(id: 1, area: fixture.desktop.area.insetBy(dx: 1, dy: 0))
    for (desktop, navigating) in [(other, true), (resized, true), (fixture.desktop, false)] {
        var cache = fixture.cache
        let result = cache.lookup(on: desktop, navigating: navigating, now: 10.1) { _, _ in
            Issue.record("Ineligible lookup must not refresh windows")
            return []
        }
        #expect(result == nil)
        #expect(cache.isEmpty)
    }
}

@MainActor @Test func failedRefreshDropsFramesAndPartialScanCannotRefillCache() {
    let fixture = NavigationFixture()
    let desktop = fixture.desktop
    var cache = fixture.cache
    let result = cache.lookup(on: desktop, navigating: true, now: 10.2) { _, _ in nil }
    #expect(result == nil)
    #expect(cache.frames == nil)
    cache.store(on: desktop, windows: [1], frames: [1: desktop.area], complete: false, now: 11)
    #expect(cache.isEmpty)
    cache.store(on: desktop, windows: [1], frames: [1: desktop.area], complete: true, now: 11)
    let fresh = cache.lookup(on: desktop, navigating: true, now: 12) { ids, _ in ids }
    #expect(fresh == [1])
}

@MainActor @Test func navigationRetainsSeparateSpacesAndRejectsLateValidation() {
    let fixture = NavigationFixture()
    var cache = fixture.cache
    let a = fixture.desktop
    let b = Desktop(id: 2, area: a.area)
    cache.enter(b.id)
    #expect(cache.isEmpty)
    cache.store(on: b, windows: [4, 5], frames: [4: b.area], complete: true)
    let old = cache.revision
    cache.enter(a.id)
    #expect(cache.expired)
    #expect(cache.candidates(on: a) == [1, 2])
    cache.renew(on: a, revision: old)
    #expect(cache.expired)
    cache.renew(on: a, revision: cache.revision)
    #expect(!cache.expired)
    #expect(cache.frames == [1: a.area])
    cache.invalidate()
    #expect(cache.candidates(on: a) == nil)
    #expect(cache.candidates(on: b) == [4, 5])
    cache.removeAll()
    #expect(cache.candidates(on: b) == nil)
}

@Test func backgroundSnapshotChecksOwnershipAndAdditionalWindows() {
    let snapshot = NavigationSnapshot(owners: [1: 24, 2: 25, 3: 26])
    #expect(snapshot.matches([1: 24, 2: 25]) { $0 != 26 })
    #expect(!snapshot.matches([1: 24, 2: 25]) { _ in true })
    #expect(!snapshot.matches([1: 25, 2: 25]) { _ in false })
    #expect(!snapshot.matches([4: 24]) { _ in false })
}

@Test func queuedArrowRequiresSameSpaceGenerationAndFreshEvent() {
    let arrow = SpaceArrow(command: .left, space: 22, generation: 7, event: 1)
    #expect(arrow.valid(on: 22, generation: 7, now: 1.2))
    #expect(!arrow.valid(on: 21, generation: 7, now: 1.2))
    #expect(!arrow.valid(on: 22, generation: 8, now: 1.2))
    #expect(!arrow.valid(on: 22, generation: 7, now: 1.6))
}

@Test func navigationUsesSpaceLocalGeometryDuringMissionControl() {
    let area = CGRect(x: 0, y: 32, width: 1920, height: 1211)
    let parked = CGRect(x: 1915, y: 44, width: 1896, height: 1187)
    let translated = parked.offsetBy(dx: -1896, dy: 0)
    #expect(Window.navigationFrame(listed: translated, local: parked, area: area) == parked)
    let outside = parked.offsetBy(dx: 800, dy: 0)
    #expect(Window.navigationFrame(listed: outside, local: parked, area: area) == parked)
    #expect(Window.navigationFrame(listed: translated, local: outside, area: area) == nil)
    #expect(Window.navigationFrame(listed: translated, local: nil, area: area) == translated)
}
