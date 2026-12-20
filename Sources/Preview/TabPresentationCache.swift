import AppKit
import Columns

@MainActor
struct TabPresentationCache {
    private struct Entry {
        let record: SavedWindow
        let name: String
        let icon: NSImage?
        var title: String?
    }

    private var entries: [UInt32: Entry] = [:]

    mutating func retain(_ ids: Set<UInt32>, refreshTitles: Bool) {
        for id in entries.keys {
            if !ids.contains(id) { entries[id] = nil }
            else if refreshTitles { entries[id]?.title = nil }
        }
    }

    @discardableResult
    mutating func invalidateTitle(owner: pid_t, window: UInt32?) -> Bool {
        var changed = false
        for (id, entry) in entries where entry.record.pid == owner && entry.title != nil {
            guard window == nil || window == id else { continue }
            entries[id]?.title = nil
            changed = true
        }
        return changed
    }

    mutating func item(for record: SavedWindow, needsTitle: Bool, name: @autoclosure () -> String,
                       icon: @autoclosure () -> NSImage?, readTitle: () -> String?) -> MenuWindow {
        let id = record.id
        var entry: Entry
        if let cached = entries[id], cached.record.matches(record) {
            entry = cached
        } else {
            entry = Entry(record: record, name: name(), icon: icon())
            entries[id] = entry
        }
        var label = entry.name
        if needsTitle {
            if entry.title == nil {
                entry.title = readTitle()
                entries[id] = entry
            }
            let title = entry.title ?? ""
            label += " — " + (title.isEmpty ? String(id) : title)
        } else if entry.title != nil {
            entries[id]?.title = nil
        }
        return MenuWindow(record: record, name: label, icon: entry.icon)
    }
}
