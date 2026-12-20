import Columns
import Foundation
import Testing
@testable import Preview

private func tab(_ id: UInt32, pid: Int32 = 8, launch: TimeInterval = 1, space: UInt64 = 2,
                 x: CGFloat = 0) -> SavedWindow {
    SavedWindow(space: space, id: id, pid: pid, launch: Date(timeIntervalSince1970: launch),
                frame: CGRect(x: x, y: 0, width: 600, height: 500))
}

@MainActor @Test func repeatedNavigationReadsOneTitleAndKeepsCurrentGeometry() {
    var cache = TabPresentationCache()
    var reads = 0
    for x in 0..<60 {
        let record = tab(1, x: CGFloat(x))
        cache.retain([1], refreshTitles: false)
        let item = cache.item(for: record, needsTitle: true, name: "Editor", icon: nil) {
            reads += 1
            return "Document"
        }
        #expect(item.record == record)
        #expect(item.name == "Editor — Document")
    }
    #expect(reads == 1)
}

@MainActor @Test func titleNotificationsInvalidateOnlyMatchingWindowOrOwner() {
    var cache = TabPresentationCache()
    var reads: [UInt32: Int] = [:]
    func refresh() {
        for window in [tab(1), tab(2), tab(3, pid: 9)] {
            _ = cache.item(for: window, needsTitle: true, name: "App", icon: nil) {
                reads[window.id, default: 0] += 1
                return "Title"
            }
        }
    }
    refresh()
    let ignored = cache.invalidateTitle(owner: 9, window: 1)
    #expect(!ignored)
    let invalidated = cache.invalidateTitle(owner: 8, window: 2)
    #expect(invalidated)
    refresh()
    #expect(reads == [1: 1, 2: 2, 3: 1])
    cache.invalidateTitle(owner: 8, window: nil)
    refresh()
    #expect(reads == [1: 2, 2: 3, 3: 1])
    cache.retain([1, 3], refreshTitles: false)
    refresh()
    #expect(reads == [1: 2, 2: 4, 3: 1])
    cache.retain([1, 2, 3], refreshTitles: true)
    refresh()
    #expect(reads == [1: 3, 2: 5, 3: 2])
}

@MainActor @Test func reusedIDsAndChangingGroupsDoNotReuseStaleLabels() {
    var cache = TabPresentationCache()
    var reads = 0
    func label(_ record: SavedWindow, shared: Bool = true) -> String {
        cache.item(for: record, needsTitle: shared, name: "A — B", icon: nil) {
            reads += 1
            return String(reads)
        }.name
    }
    #expect(label(tab(1)) == "A — B — 1")
    #expect(label(tab(1, pid: 9)) == "A — B — 2")
    #expect(label(tab(1, pid: 9, launch: 2)) == "A — B — 3")
    let moved = tab(1, pid: 9, launch: 2, space: 3)
    #expect(label(moved) == "A — B — 4")
    #expect(label(moved, shared: false) == "A — B")
    #expect(label(moved) == "A — B — 5")
}

@MainActor @Test func unavailableTitleRetriesButEmptyTitleUsesStableFallback() {
    var cache = TabPresentationCache()
    let first = cache.item(for: tab(7), needsTitle: true, name: "App", icon: nil) { nil }
    let second = cache.item(for: tab(7), needsTitle: true, name: "App", icon: nil) { "" }
    let third = cache.item(for: tab(7), needsTitle: true, name: "App", icon: nil) {
        Issue.record("Empty title should be cached")
        return nil
    }
    #expect([first.name, second.name, third.name] == Array(repeating: "App — 7", count: 3))
}
