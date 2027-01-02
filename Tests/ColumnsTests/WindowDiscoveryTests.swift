import Foundation
import Testing
@testable import Preview

@MainActor private final class DiscoveryProbe {
    let desktop = Desktop(id: 7, area: CGRect(x: 0, y: 0, width: 1200, height: 800))
    let discovery = WindowDiscovery<UInt32>()
    let stats = Performance()
    var refreshed: [UInt32]? = [2, 1]
    var current: UInt64? = 7
    var calls: [String] = []

    init() {
        discovery.cache.store(on: desktop, windows: [1, 2], frames: [1: desktop.area], complete: true, now: .infinity)
    }

    func discover(navigating: Bool = true) -> WindowDiscovery<UInt32>.Inventory? {
        discovery.discover(on: desktop, navigating: navigating, fading: 9, stats: stats, refresh: { ids, space in
            calls.append("refresh")
            #expect(ids == [1, 2] && space.id == 7)
            return refreshed
        }, scan: { space, fading, floating, pending in
            calls.append("scan")
            #expect(space.id == 7 && fading == 9)
            floating(3)
            floating(4)
            pending()
            return [1, 5]
        }, currentID: {
            calls.append("currentID")
            return current
        })
    }
}

@MainActor @Test func discoveryHitOnlyRefreshesWindowServerOrder() throws {
    let probe = DiscoveryProbe()
    let result = try #require(probe.discover())
    #expect(probe.calls == ["refresh"])
    #expect(result.fromCache && result.windows == [2, 1])
    #expect(result.floating.isEmpty && !result.pending)
    #expect(probe.discovery.cache.frames == [1: probe.desktop.area])
    #expect(probe.stats.hits == 1 && probe.stats.scans == 0)
    #expect(probe.stats.stageSummary["cacheRefresh"]?["count"] == 1)
    #expect(probe.stats.stageSummary["scan"]?["count"] == 0)
}

@MainActor @Test func discoveryFailedRefreshScansOnceAndPreservesPartialResults() throws {
    let probe = DiscoveryProbe()
    probe.refreshed = nil
    let result = try #require(probe.discover())
    #expect(probe.calls == ["refresh", "scan", "currentID"])
    #expect(!result.fromCache && result.windows == [1, 5])
    #expect(result.floating == [3, 4] && result.pending)
    #expect(probe.discovery.cache.isEmpty)
    #expect(probe.stats.hits == 0 && probe.stats.scans == 1)
    #expect(probe.stats.stageSummary["cacheRefresh"]?["count"] == 1)
    #expect(probe.stats.stageSummary["scan"]?["count"] == 1)
}

@MainActor @Test func discoveryNonArrowBypassesCacheAndArrowTelemetry() throws {
    let probe = DiscoveryProbe()
    let result = try #require(probe.discover(navigating: false))
    #expect(probe.calls == ["scan", "currentID"])
    #expect(!result.fromCache && probe.discovery.cache.isEmpty)
    #expect(probe.stats.hits == 0 && probe.stats.scans == 0)
    #expect(probe.stats.stageSummary["scan"]?["count"] == 0)
}

@MainActor @Test func discoveryDiscardsResultsIfSpaceChangesDuringScan() {
    let probe = DiscoveryProbe()
    probe.discovery.cache.invalidate()
    probe.current = 8
    let result = probe.discover()
    #expect(result == nil)
    #expect(probe.calls == ["scan", "currentID"])
    #expect(probe.stats.scans == 1)
}

@MainActor @Test func validatedSpaceReturnUsesLiveWindowsWithoutCountingAnArrow() throws {
    let probe = DiscoveryProbe()
    let discovery = probe.discovery
    discovery.cache.enter(probe.desktop.id)
    discovery.cache.renew(on: probe.desktop, revision: discovery.cache.revision)
    let inventory = try #require(discovery.discover(on: probe.desktop, navigating: false, fading: nil,
        stats: probe.stats, refresh: { windows, _ in Array(windows.reversed()) },
        scan: { _, _, _, _ in Issue.record("Unexpected scan"); return [] },
        currentID: { probe.desktop.id }, returning: true))
    #expect(inventory.fromCache && inventory.windows == [2, 1])
    #expect(probe.stats.hits == 0 && probe.stats.scans == 0)
}
