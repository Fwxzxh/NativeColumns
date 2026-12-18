import Columns
import Foundation
import Testing

private let screen = CGRect(x: 0, y: 30, width: 2560, height: 1410)
private func member(_ id: UInt32, launch: Double = 1) -> SavedWindow {
    SavedWindow(space: 4, id: id, pid: 42, launch: Date(timeIntervalSince1970: launch), frame: screen)
}

@Test func preservesScrolledStackAcrossFloatingAndRestart() throws {
    var strip = Strip()
    strip.update(windows: [1,2,3,4], focused: 1)
    _ = strip.navigate(.moveRight, from: 1, area: screen, minimums: [1:.zero,2:.zero])
    _ = strip.navigate(.taller, from: 1)
    _ = strip.navigate(.fullWidth, from: 4)
    let expected = strip.allFrames(in: screen, minimums: [1:.zero,2:.zero,3:.zero,4:.zero], focus: 4)
    #expect(strip.offset > 0)
    let members = strip.order.map { member($0) }
    var journal = try JSONDecoder().decode(Journal.self, from: Data(#"{"entries":[]}"#.utf8))
    for w in members { journal.remember(w) }
    journal.capture(strip, in: 4)
    for w in members { journal.forget(w) }
    #expect(journal.entries.isEmpty)
    let restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    var layout = try #require(restored.snapshots?[4]?.recall(members.reversed()))
    #expect(layout.order == [2,1,3,4])
    #expect(layout.current == 4)
    #expect(layout.offset == strip.offset)
    let frames = layout.allFrames(in: screen, minimums: [1:.zero,2:.zero,3:.zero,4:.zero], focus: 4)
    #expect(frames == expected)
    #expect(frames[1]?.height != frames[2]?.height)
    #expect(frames[4]?.width == 2536)
}

@Test func cacheDropsClosedAndReusedWindows() {
    var strip = Strip()
    strip.update(windows: [1,2,3], focused: 1)
    let snapshot = LayoutSnapshot(strip, members: strip.order.map { member($0) })
    #expect(snapshot.recall([member(1, launch: 2)]) == nil)
    let next = snapshot.recall([member(4),member(1,launch: 2),member(3)])
    #expect(next?.order == [3,4,1])
    #expect(next?.current == 3)
}

@Test func customInsetsAreRelativeToMenuBar() {
    var gaps = Gaps()
    gaps.top = 0
    gaps.bottom = 10
    gaps.left = 4
    gaps.right = 8
    gaps.inner = 6
    var strip = Strip()
    strip.update(windows: [1,2], focused: 1)
    let frames = strip.allFrames(in: gaps.container(screen), minimums: [1:.zero,2:.zero,3:.zero,4:.zero], focus: 1, gap: gaps.spacing)
    #expect(frames[1] == CGRect(x: 4, y: 30, width: 1271, height: 1400))
    #expect(frames[2] == CGRect(x: 1281, y: 30, width: 1271, height: 1400))
    let invalid = gaps.set("top", 81)
    #expect(!invalid && gaps.top == 0)
}

@Test func partialSpaceFramesDoNotReorderOrResetFullWidth() {
    var strip = Strip()
    strip.update(windows: [1,2,3,4], focused: 1)
    _ = strip.navigate(.fullWidth, from: 1)
    _ = strip.navigate(.moveLeft, from: 3)
    _ = strip.navigate(.toggleTabs, from: 3)
    let original = LayoutSnapshot(strip, members: strip.order.map { member($0) })
    var scan = SpaceScan()
    let scans: [[UInt32]] = [[], [2,4], [3,2,4], [3,2,4,1]]
    for (i, ids) in scans.enumerated() {
        let wait = scan.shouldWait(space: 4, reference: original, live: ids.map { member($0) },
                                   excluding: [], now: Double(i) * 0.21)
        #expect(wait == (i < 3))
        if !wait { strip.update(windows: ids, focused: 1) }
    }
    #expect(strip.order == [1,2,3,4])
    #expect(strip.tabGroups.first?.ids == [2,3])
    let frames = strip.allFrames(in: screen, minimums: [1:.zero,2:.zero,3:.zero,4:.zero], focus: 1)
    #expect(frames[1]?.width == 2536)
}

@Test func confirmedCloseReflowsAndSlowWindowCanRecover() {
    var strip = Strip()
    strip.update(windows: [1,2,3], focused: 1)
    _ = strip.navigate(.fullWidth, from: 1)
    let original = LayoutSnapshot(strip, members: strip.order.map { member($0) })
    let rest = [member(3), member(2)]
    var scan = SpaceScan()
    #expect(scan.shouldWait(space: 4, reference: original, live: rest, excluding: [], now: 0) == true)
    #expect(scan.shouldWait(space: 4, reference: original, live: rest, excluding: [], now: 0.65) == false)
    #expect(scan.needsFollowUp)
    #expect(scan.shouldWait(space: 4, reference: original, live: rest, excluding: [], now: 2.15) == false)
    #expect(!scan.needsFollowUp)
    strip.update(windows: [3,2], focused: 2)
    #expect(strip.order == [2,3])
    var reused = strip
    scan.reinsert(in: &reused, space: 4, live: rest + [member(1, launch: 2)], now: 1)
    #expect(reused.order == [2,3])
    scan.reinsert(in: &reused, space: 4, live: rest + [member(1)], now: 17)
    #expect(reused.order == [2,3])
    scan.reinsert(in: &strip, space: 4, live: rest + [member(1)], now: 3)
    #expect(strip.order == [1,2,3])
    let frames = strip.allFrames(in: screen, minimums: [1:.zero,2:.zero,3:.zero], focus: 1)
    #expect(frames[1]?.width == 2536)
}

@Test func switchingSpacesResetsMissingWindowObservationAndSkipsFloating() {
    var strip = Strip()
    strip.update(windows: [1,2], focused: 1)
    let original = LayoutSnapshot(strip, members: [member(1),member(2)])
    var scan = SpaceScan()
    #expect(scan.shouldWait(space: 4, reference: original, live: [member(2)], excluding: [], now: 0) == true)
    scan.resetObservation()
    #expect(scan.shouldWait(space: 4, reference: original, live: [member(2)], excluding: [], now: 5) == true)
    #expect(scan.shouldWait(space: 4, reference: original, live: [member(2)], excluding: [1], now: 5.1) == false)
}

@Test func onlyConfirmedClosuresBypassSpaceGracePeriod() {
    var strip = Strip()
    strip.update(windows: [1,2,3], focused: 1)
    let original = LayoutSnapshot(strip, members: strip.order.map { member($0) })
    for (known, wait) in [([1,2,3],true), ([1,2],true), ([],true), ([1],false), ([1,9],false)] {
        var scan = SpaceScan()
        let result = scan.shouldWait(space: 4, reference: original, live: [member(1)],
                                     excluding: [], now: 0, sameDesktop: true, existing: { Set(known.map(UInt32.init)) })
        #expect(result == wait)
    }
}

@Test func retainedClosingWindowReflowsEarlierOnlyOnSettledDesktop() {
    var strip = Strip()
    strip.update(windows: [1,2], focused: 2)
    let original = LayoutSnapshot(strip, members: [member(1),member(2)])
    for settled in [true, false] {
        var scan = SpaceScan()
        let first = scan.shouldWait(space: 4, reference: original, live: [member(1)], excluding: [],
                                    now: 1, sameDesktop: settled, existing: { [1,2] })
        let second = scan.shouldWait(space: 4, reference: original, live: [member(1)], excluding: [],
                                     now: 1.21, sameDesktop: settled, existing: { [1,2] })
        #expect(first)
        #expect(second == !settled)
        #expect(scan.needsFollowUp == settled)
    }
}

@Test func overlappingAbsencesPreserveFullWidth() {
    var strip = Strip()
    strip.update(windows: [1,2,3], focused: 1)
    _ = strip.navigate(.fullWidth, from: 1)
    var scan = SpaceScan()
    for (time, remaining) in [(0.0, [UInt32(2),3]), (1.0, [UInt32(3)])] {
        let snapshot = LayoutSnapshot(strip, members: strip.order.map { member($0) })
        let live = remaining.map { member($0) }
        for step in [0.0, 0.7] {
            _ = scan.shouldWait(space: 4, reference: snapshot, live: live, excluding: [], now: time + step)
        }
        strip.update(windows: remaining, focused: 3)
    }
    scan.reinsert(in: &strip, space: 4, live: [member(1),member(2),member(3)], now: 2)
    strip.update(windows: [3,2,1], focused: 1)
    #expect(strip.order == [1,2,3])
    let frames = strip.allFrames(in: screen, minimums: [1:.zero,2:.zero,3:.zero], focus: 1)
    #expect(frames[1]?.width == 2536)
}

@Test(arguments: [false, true])
func staggeredAbsencesPreserveOrderInEveryReturnSequence(tabbed: Bool) {
    let sequences: [[UInt32]] = [[1,2], [2,1], [1,2,3], [1,3,2], [2,1,3], [2,3,1], [3,1,2], [3,2,1]]
    for hidden in sequences {
        var strip = Strip()
        let last = UInt32(hidden.count + 1)
        let all = Array(1...last)
        strip.update(windows: all, focused: last)
        if tabbed {
            _ = strip.navigate(.moveLeft, from: 2)
            _ = strip.navigate(.toggleTabs, from: 2)
        }
        _ = strip.navigate(.fullWidth, from: 2)
        var scan = SpaceScan()
        for (step, id) in hidden.enumerated() {
            let snapshot = LayoutSnapshot(strip, members: strip.order.map { member($0) })
            let visible = strip.order.filter { $0 != id }
            for delay in [0.0, 0.21] {
                _ = scan.shouldWait(space: 4, reference: snapshot, live: visible.map { member($0) },
                                    excluding: [], now: Double(step) + delay, sameDesktop: true,
                                    existing: { Set(all) })
            }
            strip.update(windows: visible, focused: last)
        }
        for restored in sequences where restored.count == hidden.count {
            var layout = strip
            var pending = scan
            for id in restored {
                let visible = [id] + layout.order
                pending.reinsert(in: &layout, space: 4, live: visible.map { member($0) }, now: 60)
                layout.update(windows: visible, focused: id)
                #expect(layout.order == visible.sorted(), "Hidden \(hidden), restored \(restored), at \(id)")
            }
            if tabbed { #expect(layout.tabGroups.first?.ids == [1,2]) }
            let frames = layout.allFrames(in: screen, minimums: [1:.zero,2:.zero,3:.zero,4:.zero], focus: 2)
            #expect(frames[2]?.width == 2536)
        }
    }
}

@Test func minimizedAndHiddenWindowsSurviveLongAbsencesAndSpaceChanges() {
    var strip = Strip()
    strip.update(windows: [1,2,3,4], focused: 1)
    _ = strip.navigate(.fullWidth, from: 1)
    _ = strip.navigate(.moveLeft, from: 3)
    _ = strip.navigate(.toggleTabs, from: 3)
    let members = strip.order.map { member($0) }
    let reference = LayoutSnapshot(strip, members: members)
    var scan = SpaceScan()
    for t in [0.0, 0.7] {
        _ = scan.shouldWait(space: 4, reference: reference, live: [member(2),member(4)],
                            excluding: [], now: t, existing: { [1,2,3,4] })
    }
    strip.update(windows: [2,4], focused: 4)
    scan.resetObservation()
    var wrong = strip
    scan.reinsert(in: &wrong, space: 5, live: members, now: 60)
    scan.reinsert(in: &wrong, space: 4, live: [member(1, launch: 7),member(2),member(4)], now: 70)
    #expect(wrong.order == [2,4])
    scan.reinsert(in: &strip, space: 4, live: members, now: 3600)
    #expect(strip.order == [1,2,3,4])
    #expect(strip.tabGroups.first?.ids == [2,3])
    let sizes = Dictionary(uniqueKeysWithValues: members.map { ($0.id, CGSize.zero) })
    #expect(strip.allFrames(in: screen, minimums: sizes, focus: 1)[1]?.width == 2536)
    scan.reinsert(in: &wrong, space: 4, live: members, now: 3601)
    #expect(wrong.order == [2,4])
}

@Test func rapidSpaceChangesNeverConfirmAnUnsettledPartialScan() {
    var strip = Strip()
    strip.update(windows: [1,2], focused: 1)
    var scan = SpaceScan()
    var focus = SpaceFocus()
    for i in 0..<1000 {
        let space = UInt64(i % 4 + 1)
        let live = strip.order.map { SavedWindow(space: space, id: $0, pid: 42, launch: member($0).launch, frame: screen) }
        let snapshot = LayoutSnapshot(strip, members: live)
        let now = Double(i) * 0.06
        scan.resetObservation()
        let wait = scan.shouldWait(space: space, reference: snapshot, live: [live[0]],
                                   excluding: [], now: now, existing: { [1] })
        #expect(wait)
        let settled = scan.shouldWait(space: space, reference: snapshot, live: live,
                                      excluding: [], now: now + 0.03)
        #expect(!settled)
        let selected = live[(i / 4) % 2]
        focus.remember(selected)
        #expect(focus.preferred(in: space, live: live) == selected)
    }
}

@Test func initialWidthsRespectManualChangesAndRecalledColumns() throws {
    var strip = Strip()
    strip.update(windows: [1,2], focused: 1, initialWidths: [1:60])
    _ = strip.navigate(.grow, from: 1)
    strip.insertOpening(3, initialWidth: 30)
    strip.update(windows: [1,2,3], focused: 3, initialWidths: [1:60])
    let snapshot = LayoutSnapshot(strip, members: strip.order.map { member($0) })
    var restored = try #require(snapshot.recall([1,2,3,4].map { member($0) }, initialWidths: [1:60,4:45]))
    let frames = restored.allFrames(in: CGRect(x: 0, y: 0, width: 1000, height: 800),
        minimums: [1:.zero,2:.zero,3:.zero,4:.zero], focus: 1, gap: 0)
    #expect(frames[1]?.width == 650)
    #expect(frames[3]?.width == 300)
    #expect(frames[4]?.width == 450)
}

@Test func inactiveInspectionExcludesUnmanagedAndReusedWindows() throws {
    var strip = Strip()
    strip.update(windows: [1, 2, 3], focused: 2)
    let snapshot = LayoutSnapshot(strip, members: [member(1), member(2), member(3)])
    let reused = member(2, launch: 9)
    let live = [member(3), member(4), reused, member(1)]
    let inspected = try #require(snapshot.survivingLayout(live))
    #expect(inspected.order == [1, 3])
    #expect(snapshot.lastFocused == 2)
    #expect(!snapshot.contains(reused))
    #expect(!snapshot.contains(member(4)))
    #expect(snapshot.survivingLayout([reused]) == nil)
}
