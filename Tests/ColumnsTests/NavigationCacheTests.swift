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
