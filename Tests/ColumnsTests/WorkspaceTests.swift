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
