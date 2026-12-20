import Columns
import Foundation
import Testing
@testable import Preview

private struct CommitScene {
    let windows = (1...3).map { id in
        SavedWindow(space: 4, id: UInt32(id), pid: 10, launch: .distantPast,
                    frame: CGRect(x: id * 100, y: 0, width: 800, height: 600))
    }

    func commit(included: [UInt32] = [1, 2, 3], pending: Bool = false) -> LayoutCommit<SavedWindow>? {
        var strip = Strip()
        strip.update(windows: windows.map(\.id), focused: 2)
        let frames = Dictionary(uniqueKeysWithValues: included.map { ($0, CGRect.zero) })
        let plan = LayoutPlanner.Plan(strip: strip, focus: 2, frames: frames, travel: 0, opening: nil, recalledFocus: nil)
        let inventory = WindowDiscovery<SavedWindow>.Inventory(windows: windows, floating: [], pending: pending, fromCache: false)
        return LayoutCommit(plan: plan, inventory: inventory, id: { $0.id })
    }
}

@MainActor @Test func layoutCommitSavesBothEdgesBeforePublishingAndPresenting() throws {
    let scene = CommitScene()
    let commit = try #require(scene.commit())
    var journal = Journal()
    journal.remember(scene.windows[1])
    var events: [String] = []
    commit.apply(journal: journal, record: { $0 }, save: { saved in
        events.append("save")
        for window in scene.windows { #expect(saved.original(for: window) == window.frame) }
    }, publish: { updated in
        events.append("publish")
        journal = updated
    }, present: {
        events.append("present")
        #expect(journal.entries.count == 3)
    })
    #expect(events == ["save", "publish", "present"])
    #expect(commit.cacheable && commit.selected.id == 2)
}

@MainActor @Test func layoutCommitFailedBackupPreventsPublicationAndMovement() throws {
    enum Failure: Error { case write }
    let scene = CommitScene()
    let commit = try #require(scene.commit())
    var journal = Journal()
    journal.remember(scene.windows[0])
    #expect(throws: Failure.write) {
        try commit.apply(journal: journal, record: { $0 }, save: { _ in throw Failure.write },
                         publish: { _ in Issue.record("Published after failed backup") },
                         present: { Issue.record("Moved windows after failed backup") })
    }
    #expect(journal.entries == [scene.windows[0]])
}

@MainActor @Test func layoutCommitReusesOriginalFramesWithoutAnotherWrite() throws {
    let scene = CommitScene()
    let commit = try #require(scene.commit())
    var journal = Journal()
    for w in scene.windows {
        journal.remember(SavedWindow(space: w.space, id: w.id, pid: w.pid, launch: w.launch, frame: .zero))
    }
    var events: [String] = []
    commit.apply(journal: journal, record: { $0 }, save: { _ in Issue.record("Redundant write") },
                 publish: { updated in
                     #expect(updated.entries == journal.entries)
                     events.append("publish")
                 }, present: { events.append("present") })
    #expect(events == ["publish", "present"])
}

@MainActor @Test func layoutCommitRequiresFocusedFrameAndExcludesUnplacedWindows() throws {
    let scene = CommitScene()
    #expect(scene.commit(included: [1, 3]) == nil)
    let partial = try #require(scene.commit(included: [2, 3]))
    #expect(partial.participants.map(\.id) == [2, 3])
    #expect(!partial.cacheable)
    partial.apply(journal: Journal(), record: { $0 }, save: { saved in
        #expect(saved.entries == Array(scene.windows.dropFirst()))
    }, publish: { _ in }, present: {})
    let pending = try #require(scene.commit(pending: true))
    #expect(!pending.cacheable)
}
