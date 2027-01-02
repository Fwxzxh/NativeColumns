import Foundation

@MainActor
struct NavigationCache<Handle> {
    private struct Entry {
        let desktop: Desktop
        let windows: [Handle]
        let frames: [UInt32: CGRect]
        let expires: TimeInterval
    }

    private var entries: [UInt64: Entry] = [:]
    private var selected: UInt64?
    private var entry: Entry? { selected.flatMap { entries[$0] } }
    private(set) var revision = 0

    mutating func select(_ id: UInt64?) {
        selected = id
        revision &+= 1
    }

    mutating func enter(_ id: UInt64) {
        select(id)
        if let entry {
            entries[id] = Entry(desktop: entry.desktop, windows: entry.windows,
                                frames: entry.frames, expires: 0)
        }
    }

    func candidates(on desktop: Desktop) -> [Handle]? {
        guard let cached = entries[desktop.id], cached.desktop.area == desktop.area else { return nil }
        return cached.windows
    }

    mutating func renew(on desktop: Desktop, revision token: Int) {
        guard revision == token, let old = entries[desktop.id], old.desktop.area == desktop.area else { return }
        entries[desktop.id] = Entry(desktop: desktop, windows: old.windows, frames: old.frames,
                                    expires: ProcessInfo.processInfo.systemUptime + 1.5)
        revision &+= 1
    }

    mutating func removeAll() {
        entries.removeAll()
        select(nil)
    }

    var expired: Bool {
        guard let entry else { return false }
        return ProcessInfo.processInfo.systemUptime >= entry.expires
    }
    var isEmpty: Bool { entry == nil }
    var frames: [UInt32: CGRect]? { entry?.frames }

    mutating func invalidate() {
        if let selected { entries[selected] = nil }
        revision &+= 1
    }

    mutating func lookup(on desktop: Desktop, navigating: Bool,
                         now: @autoclosure () -> TimeInterval = ProcessInfo.processInfo.systemUptime,
                         refresh: ([Handle], Desktop) -> [Handle]?) -> [Handle]? {
        select(desktop.id)
        guard navigating, let entry, entry.desktop.id == desktop.id, entry.desktop.area == desktop.area,
              now() < entry.expires, let windows = refresh(entry.windows, desktop) else {
            invalidate()
            return nil
        }
        return windows
    }

    mutating func store(on desktop: Desktop, windows: [Handle], frames: [UInt32: CGRect], complete: Bool,
                        now: @autoclosure () -> TimeInterval = ProcessInfo.processInfo.systemUptime) {
        select(desktop.id)
        guard complete else { invalidate(); return }
        if entries.count >= 16, entry == nil, let oldest = entries.min(by: { $0.value.expires < $1.value.expires }) {
            entries[oldest.key] = nil
        }
        // Repeated arrows must not postpone the next inventory check.
        let expires = entry?.expires ?? (now() + 1.5)
        entries[desktop.id] = Entry(desktop: desktop, windows: windows, frames: frames, expires: expires)
    }
}
