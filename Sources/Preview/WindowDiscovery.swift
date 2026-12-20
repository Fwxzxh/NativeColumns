@MainActor
final class WindowDiscovery<Handle> {
    struct Inventory {
        var windows: [Handle]
        let floating: [Handle]
        let pending: Bool
        let fromCache: Bool
    }

    var cache = NavigationCache<Handle>()

    func discover(on desktop: Desktop, navigating: Bool, fading: UInt32?, stats: Performance,
                  refresh: ([Handle], Desktop) -> [Handle]?,
                  scan: (Desktop, UInt32?, (Handle) -> Void, () -> Void) -> [Handle],
                  currentID: () -> UInt64?) -> Inventory? {
        let cached = cache.lookup(on: desktop, navigating: navigating) { windows, desktop in
            stats.measure(.cacheRefresh) { refresh(windows, desktop) }
        }
        if let cached {
            stats.hits += 1
            return Inventory(windows: cached, floating: [], pending: false, fromCache: true)
        }

        var floating: [Handle] = []
        var pending = false
        let windows = stats.measure(.scan, enabled: navigating) {
            scan(desktop, fading, { floating.append($0) }, { pending = true })
        }
        if navigating { stats.scans += 1 }
        // The Space may have changed while waiting for AX responses.
        guard currentID() == desktop.id else { return nil }
        return Inventory(windows: windows, floating: floating, pending: pending, fromCache: false)
    }
}

extension WindowDiscovery where Handle == Window {
    func discover(on desktop: Desktop, navigating: Bool, fading: UInt32?, stats: Performance) -> Inventory? {
        discover(on: desktop, navigating: navigating, fading: fading, stats: stats,
                 refresh: Window.refreshNavigation, scan: { desktop, fading, floating, pending in
                     Window.scan(desktop, fading: fading, onFloating: floating, pending: pending)
                 }, currentID: Desktop.currentID)
    }
}
