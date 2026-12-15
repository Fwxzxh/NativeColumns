import Columns
import Foundation
import Testing

private let area = CGRect(x: 0, y: 30, width: 2560, height: 1410)
private let live = (1...4).map { SavedWindow(space: 7, id: UInt32($0), pid: 5, launch: .distantPast, frame: area) }
private let sizes = Dictionary(uniqueKeysWithValues: live.map { ($0.id, CGSize.zero) })

@Test func floatingMiddleColumnRestoresScrollAndFullWidth() throws {
    var layout = Strip()
    layout.update(windows: [1,2,3], focused: 2)
    _ = layout.navigate(.fullWidth, from: 2)
    let before = layout.allFrames(in: area, minimums: sizes, focus: 2)
    var journal = Journal()
    journal.detach(live[1], from: layout, live: live)
    layout.update(windows: [1,3], focused: 1)
    _ = layout.allFrames(in: area, minimums: sizes, focus: 1)
    journal = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    layout = journal.reattach(live[1], to: layout, live: live)
    let after = layout.allFrames(in: area, minimums: sizes, focus: 2)
    #expect(before == after)
    #expect(layout.order == [1,2,3])
}

@Test func returnToStackPreservesHeightAndOtherEdits() {
    var s = Strip()
    var j = Journal()
    s.update(windows: [1,2,3], focused: 2)
    _ = s.navigate(.moveLeft, from: 2)
    _ = s.navigate(.taller, from: 2)
    let before = s.allFrames(in: area, minimums: sizes, focus: 2)
    j.detach(live[1], from: s, live: live)
    s.update(windows: [1,3,4], focused: 3)
    _ = s.navigate(.grow, from: 3)
    s = j.reattach(live[1], to: s, live: live)
    let after = s.allFrames(in: area, minimums: sizes, focus: 2)
    #expect(s.order == [1,2,3,4])
    #expect(after[2] == before[2])
    #expect(after[3]!.width > before[3]!.width)
}

@Test func twoFloatingWindowsCanReturnInEitherOrder() {
    for order in [[0,1],[1,0]] {
        var s = Strip()
        var j = Journal()
        s.update(windows: [1,2], focused: 1)
        _ = s.navigate(.moveLeft, from: 2)
        j.detach(live[0], from: s, live: live)
        s.update(windows: [2], focused: 2)
        j.detach(live[1], from: s, live: live)
        s = Strip()
        for i in order { s = j.reattach(live[i], to: s, live: live) }
        let frames = s.allFrames(in: area, minimums: sizes, focus: 1)
        #expect(s.order == [1,2])
        #expect(frames[1]?.width == 2536)
        #expect(frames[2]?.height == 687)
    }
}

@Test func returnAfterClosingNeighborDoesNotUseRecycledIdentity() {
    var s = Strip()
    var j = Journal()
    s.update(windows: [1,2,3], focused: 2)
    _ = s.navigate(.moveLeft, from: 2)
    j.detach(live[1], from: s, live: live)
    let replacement = SavedWindow(space: 7, id: 1, pid: 8, launch: Date(), frame: area)
    s.update(windows: [3], focused: 3)
    s.update(windows: [3,1], focused: 3)
    let now = [replacement,live[1],live[2]]
    s = j.reattach(live[1], to: s, live: now)
    #expect(s.order == [2,3,1])
    let frames = s.allFrames(in: area, minimums: sizes, focus: 2)
    #expect(frames[2]?.height == 1386)
}

@Test func latestFloatingFrameSurvivesSubsequentToggles() {
    var s = Strip()
    var j = Journal()
    s.update(windows: [1], focused: 1)
    _ = s.navigate(.fullWidth, from: 1)
    j.remember(live[0])
    j.detach(live[0], from: s, live: live)
    let moved = SavedWindow(space: 7, id: 1, pid: 5, launch: .distantPast,
                            frame: CGRect(x: 80,y: 100,width: 900,height: 600))
    s = j.reattach(moved, to: Strip(), live: [moved])
    j.remember(moved)
    s.update(windows: [1,2], focused: 1)
    let frames = s.allFrames(in: area, minimums: sizes, focus: 1)
    #expect(frames[1]?.width == 2536)
    #expect(j.original(for: live[0]) == moved.frame)
}
