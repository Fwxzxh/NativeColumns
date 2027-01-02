import AppKit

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
                  currentID: () -> UInt64?, returning: Bool = false) -> Inventory? {
        let cached = cache.lookup(on: desktop, navigating: navigating || returning) { windows, desktop in
            stats.measure(.cacheRefresh) { refresh(windows, desktop) }
        }
        if let cached {
            if navigating { stats.hits += 1 }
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

// Read only WindowServer metadata off the main actor. AX handles and
// NSRunningApplication instances never leave the manager.
struct NavigationSnapshot: Sendable {
    let owners: [UInt32: pid_t]

    static func read(in area: CGRect) -> Self? {
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]] else { return nil }
        var owners: [UInt32: pid_t] = [:]
        for row in rows {
            guard row["kCGWindowLayer"] as? Int == 0,
                  let pid = row["kCGWindowOwnerPID"] as? pid_t, pid != getpid(),
                  let id = row["kCGWindowNumber"] as? UInt32,
                  let dict = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: dict), frame.intersects(area) else { continue }
            owners[id] = pid
        }
        return Self(owners: owners)
    }

    func matches(_ expected: [UInt32: pid_t], regular: (pid_t) -> Bool) -> Bool {
        expected.allSatisfy { owners[$0.key] == $0.value }
            && !owners.contains { expected[$0.key] == nil && regular($0.value) }
    }
}

extension WindowDiscovery where Handle == Window {
    func validate(_ snapshot: NavigationSnapshot?, desktop: Desktop, revision: Int) {
        guard revision == cache.revision, let snapshot, let windows = cache.candidates(on: desktop) else { return }
        let expected = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.record.pid) })
        guard snapshot.matches(expected, regular: { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular }),
              windows.allSatisfy({ !$0.app.isTerminated && !$0.app.isHidden && $0.app.launchDate == $0.record.launch })
        else { cache.invalidate(); return }
        cache.renew(on: desktop, revision: revision)
    }

    func discover(on desktop: Desktop, navigating: Bool, fading: UInt32?, stats: Performance, returning: Bool = false) -> Inventory? {
        if navigating || returning, cache.expired, cache.candidates(on: desktop) != nil {
            validate(NavigationSnapshot.read(in: desktop.area), desktop: desktop, revision: cache.revision)
        }
        return discover(on: desktop, navigating: navigating, fading: fading, stats: stats,
                 refresh: Window.refreshNavigation, scan: { desktop, fading, floating, pending in
                     Window.scan(desktop, fading: fading, onFloating: floating, pending: pending)
                 }, currentID: Desktop.currentID, returning: returning)
    }
}
