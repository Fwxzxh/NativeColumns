import Columns
import Foundation
import Testing
@testable import Preview

private func record(_ id: UInt32, space: UInt64 = 4, launch: Date = .distantPast) -> SavedWindow {
    SavedWindow(space: space, id: id, pid: 10, launch: launch, frame: .zero)
}

@Test func managedArrowUsesRealFocusWithoutBuildingHistoryRecords() throws {
    func unexpected() -> [SavedWindow] {
        Issue.record("Managed navigation must not build a second window inventory")
        return []
    }
    let result = FocusSelection(space: 4, command: .left, focused: 2, ids: [1, 2],
                                previous: [1], history: SpaceFocus(), live: unexpected())
    let selection = try #require(result)
    #expect(selection.managed == 2 && selection.anchor == 2)
    #expect(!selection.reflow && selection.closed == nil)
}

@Test func externalFocusRejectsArrowsAndOrderOnlyChanges() {
    var history = SpaceFocus()
    history.remember(record(1))
    for command: Command? in [.left, .right, nil] {
        let result = FocusSelection(space: 4, command: command, focused: 99, ids: [2, 1],
                                    previous: [1, 2], history: history, live: [record(2), record(1)])
        #expect(result == nil)
    }
    let returning = FocusSelection(space: 4, command: nil, focused: nil, ids: [1],
                                   previous: nil, history: history, live: [record(1)])
    #expect(returning == nil)
}

@Test func reflowRecoversPreviousSurvivorWithoutClaimingFocus() throws {
    var history = SpaceFocus()
    history.remember(record(2))
    history.remember(record(3))
    var reads = 0
    func live() -> [SavedWindow] { reads += 1; return [record(1), record(2)] }
    let result = FocusSelection(space: 4, command: nil, focused: 99, ids: [1, 2],
                                previous: [3, 2, 1], history: history, live: live())
    let selection = try #require(result)
    #expect(selection.reflow && selection.closed == record(3))
    #expect(selection.managed == nil && selection.anchor == 2)
    #expect(reads == 1)
}

@Test func tilingFallsBackToFirstWindowWhenHistoryIdentityIsStale() throws {
    var history = SpaceFocus()
    history.remember(record(2))
    let result = FocusSelection(space: 4, command: .tile, focused: nil, ids: [1, 2], previous: nil,
                                history: history, live: [record(1), record(2, launch: .distantFuture)])
    let selection = try #require(result)
    #expect(selection.anchor == 1 && selection.managed == nil)
    #expect(!selection.reflow && selection.closed == nil)
}

@Test func deferredFocusUsesOnlyLiveUninterruptedDestination() throws {
    let live = [record(1), record(2)]
    let result = FocusSelection(space: 4, command: .right, focused: 1, ids: [1, 2], previous: [1, 2],
                                history: SpaceFocus(), live: live)
    let selection = try #require(result)
    func target(_ source: SavedWindow, _ destination: SavedWindow, clicked: Bool = false) -> UInt32? {
        selection.handoffTarget(from: source, to: destination,
                                isLive: { target in live.contains { $0.matches(target) } }, noClick: !clicked)
    }
    #expect(target(record(1), record(2)) == 2)
    #expect(selection.managed == 1)
    #expect(target(record(1), record(2), clicked: true) == nil)
    #expect(target(record(1, space: 5), record(2)) == nil)
    #expect(target(record(2), record(1)) == nil)
    #expect(target(record(1), record(2, launch: .distantFuture)) == nil)
}

@Test func historyAnchorCannotAuthorizeDeferredFocus() throws {
    var history = SpaceFocus()
    history.remember(record(2))
    let result = FocusSelection(space: 4, command: nil, focused: 99, ids: [1, 2], previous: [1, 2, 3],
                                history: history, live: [record(1), record(2)])
    let selection = try #require(result)
    #expect(selection.anchor == 2)
    let target = selection.handoffTarget(from: record(2), to: record(1), isLive: { _ in
        Issue.record("External focus must stop the handoff before checking the destination")
        return true
    }, noClick: true)
    #expect(target == nil)
}
