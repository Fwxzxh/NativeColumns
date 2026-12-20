import Columns
import Foundation
import Testing
@testable import Preview

private enum StoreError: Error { case unavailable }

private struct FloatingScene {
    let original = SavedWindow(space: 1, id: 2, pid: 30, launch: .distantPast,
                               frame: CGRect(x: 40, y: 50, width: 600, height: 400))
    let current = SavedWindow(space: 1, id: 2, pid: 30, launch: .distantPast,
                              frame: CGRect(x: 0, y: 0, width: 900, height: 800))
    var layout = Strip()
    var journal = Journal()

    init() {
        layout.update(windows: [2], focused: 2)
        journal.remember(original)
    }
}

@Test func floatingControllerRejectsRecycledTargetsBeforeChangingState() {
    let scene = FloatingScene()
    let recycled = SavedWindow(space: 1, id: 2, pid: 30, launch: .distantFuture, frame: scene.current.frame)
    #expect(FloatingController(current: recycled, requested: scene.original) == nil)
    #expect(FloatingController(current: scene.current, requested: scene.original) != nil)
}

@Test func floatingControllerSavesBeforePlacementAndCapturesLatestFrameOnReturn() throws {
    let scene = FloatingScene()
    let controller = try #require(FloatingController(current: scene.current, requested: nil))
    var writes = [Journal]()
    var placements = [CGRect]()
    let detached = try controller.toggle(in: scene.layout, live: [scene.current], journal: scene.journal,
                                         save: { writes.append($0) }, place: { frame in
        #expect(writes.last?.exceptions == [scene.current])
        placements.append(frame)
        return true
    })
    #expect(detached.reattachedLayout == nil)
    #expect(detached.journal.entries.isEmpty)
    #expect(placements == [scene.original.frame])
    let attached = try controller.toggle(in: Strip(), live: [scene.current], journal: detached.journal,
                                         save: { writes.append($0) }, place: { _ in
        Issue.record("Reattaching must not restore the original frame")
        return false
    })
    #expect(writes.count == 2)
    #expect(writes.last?.snapshots?[1]?.contains(scene.current) == true)
    #expect(attached.reattachedLayout?.order == [2])
    #expect(attached.journal.exceptions?.isEmpty == true)
    #expect(attached.journal.original(for: scene.current) == scene.current.frame)
}

@Test func floatingControllerStopsOnFailedSaveInEitherDirection() throws {
    let scene = FloatingScene()
    let controller = try #require(FloatingController(current: scene.current, requested: nil))
    var detached = scene.journal
    detached.detach(scene.current, from: scene.layout, live: [scene.current])
    for journal in [scene.journal, detached] {
        var saves = 0
        #expect(throws: StoreError.unavailable) {
            _ = try controller.toggle(in: scene.layout, live: [scene.current], journal: journal,
                                      save: { _ in saves += 1; throw StoreError.unavailable },
                                      place: { _ in Issue.record("Moved before saving"); return false })
        }
        #expect(saves == 1)
    }
}

@Test func floatingControllerRestoresJournalWhenPlacementFails() throws {
    let scene = FloatingScene()
    let controller = try #require(FloatingController(current: scene.current, requested: scene.original))
    var writes = [Journal]()
    #expect(throws: FloatingController.Failure.placementFailed) {
        _ = try controller.toggle(in: scene.layout, live: [scene.current], journal: scene.journal,
                                  save: { writes.append($0) }, place: { _ in false })
    }
    #expect(writes.count == 2)
    #expect(writes.first?.exceptions == [scene.current])
    #expect(writes.last?.exceptions == nil)
    #expect(writes.last?.entries == [scene.original])
}

@Test func floatingControllerPropagatesRollbackWriteFailure() throws {
    let scene = FloatingScene()
    let controller = try #require(FloatingController(current: scene.current, requested: nil))
    var saves = 0
    #expect(throws: StoreError.unavailable) {
        _ = try controller.toggle(in: scene.layout, live: [scene.current], journal: scene.journal,
                                  save: { _ in
            saves += 1
            if saves == 2 { throw StoreError.unavailable }
        }, place: { _ in false })
    }
    #expect(saves == 2)
}
