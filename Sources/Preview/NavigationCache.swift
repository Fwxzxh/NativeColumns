import Foundation

@MainActor
struct NavigationCache<Handle> {
    private struct Entry {
        let desktop: Desktop
        let windows: [Handle]
        let frames: [UInt32: CGRect]
        let expires: TimeInterval
    }

    private var entry: Entry?
    var isEmpty: Bool { entry == nil }
    var frames: [UInt32: CGRect]? { entry?.frames }

    mutating func invalidate() { entry = nil }

    mutating func lookup(on desktop: Desktop, navigating: Bool,
                         now: @autoclosure () -> TimeInterval = ProcessInfo.processInfo.systemUptime,
                         refresh: ([Handle], Desktop) -> [Handle]?) -> [Handle]? {
        guard navigating, let entry, entry.desktop.id == desktop.id, entry.desktop.area == desktop.area,
              now() < entry.expires, let windows = refresh(entry.windows, desktop) else {
            invalidate()
            return nil
        }
        return windows
    }

    mutating func store(on desktop: Desktop, windows: [Handle], frames: [UInt32: CGRect], complete: Bool,
                        now: @autoclosure () -> TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard complete else { return }
        // Repeated arrow presses must not postpone the next full AX scan.
        let expires = entry?.expires ?? (now() + 1.5)
        entry = Entry(desktop: desktop, windows: windows, frames: frames, expires: expires)
    }
}
