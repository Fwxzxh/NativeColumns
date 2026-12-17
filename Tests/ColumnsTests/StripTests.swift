import Columns
import Foundation
import Testing

private func layout(_ ids: [UInt32]) -> Strip {
    var s = Strip()
    s.update(windows: ids, focused: ids.first)
    return s
}

private func frames(_ strip: Strip, _ focus: UInt32, height: CGFloat = 1036) -> [UInt32: CGRect] {
    let sizes = Dictionary(uniqueKeysWithValues: strip.order.map { ($0, CGSize(width: 200, height: 200)) })
    return strip.constrained(in: CGRect(x: 0, y: 0, width: 1236, height: height), minimums: sizes, focus: focus)
}

@Test func stackSwapAndDetach() {
    var s = layout([1,2,3])
    #expect(s.navigate(.groupRight, from: 1) == 1)
    #expect(s.order == [2,1,3])
    let f = frames(s, 1)
    #expect(f[1] == CGRect(x: 12,y: 524,width: 600,height: 500))
    #expect(f[2]?.height == 500)
    #expect(f[3]?.height == 1012)
    #expect(s.navigate(.up, from: 1) == 2)
    #expect(s.navigate(.swapDown, from: 2) == 2)
    #expect(s.order == [1,2,3])
    #expect(s.navigate(.swapRight, from: 2) == 2)
    #expect(s.order == [3,1,2])
    #expect(s.navigate(.groupLeft, from: 2) == 2)
    #expect(s.order == [3,2,1])
    #expect(frames(s, 2).count == 2)
}

@Test func focusHistoryAndRemoval() {
    var s = layout([1,2,3,4])
    #expect(s.navigate(.lastColumn, from: 1) == 4)
    #expect(s.visible == [3,4])
    s.update(windows: [4,1,2,3], focused: 4)
    #expect(s.navigate(.previous, from: 4) == 1)
    #expect(s.navigate(.previous, from: 1) == 4)
    #expect(s.navigate(.firstColumn, from: 4) == 1)
    s.update(windows: [1,2,3], focused: 1)
    #expect(s.navigate(.previous, from: 1) == nil)
    #expect(s.navigate(.left, from: 1) == nil)
}

@Test func sizeCycleAndBalance() {
    var s = layout([1,2])
    #expect(s.navigate(.larger, from: 1) == 1)
    #expect(frames(s,1)[1]?.width == 800)
    #expect(s.navigate(.right, from: 1) == 2)
    #expect(frames(s,2)[2]?.width == 600)
    #expect(s.navigate(.fullWidth, from: 2) == 2)
    #expect(frames(s,2)[2]?.width == 1212)
    #expect(frames(s,2)[1] == nil)
    #expect(s.navigate(.balance, from: 2) == 2)
    #expect(s.navigate(.grow, from: 2) == 2)
    #expect(frames(s,2)[2]?.width == 660)
    #expect(s.navigate(.smaller, from: 2) == 2)
    #expect(frames(s,2)[2]?.width == 600)
}

@Test func heightsAndInsufficientRoom() {
    var s = layout([1,2])
    #expect(s.navigate(.groupLeft, from: 2) == 2)
    #expect(s.navigate(.taller, from: 2) == 2)
    #expect(frames(s,2)[2]?.height == 550)
    #expect(s.navigate(.resetHeight, from: 2) == 2)
    #expect(frames(s,2)[2]?.height == 500)
    #expect(Set(frames(s,2,height: 400).keys) == [2])
    #expect(s.navigate(.up, from: 2) == 1)
    #expect(Set(frames(s,1,height: 400).keys) == [1])
    s.update(windows: [2,3], focused: 2)
    #expect(s.visible == [2,3])
}

@Test func openingNearFocusDoesNotTraverseOffscreenColumns() {
    var s = Strip()
    s.update(windows: [1,2,3,4], focused: 1)
    _ = s.navigate(.fullWidth, from: 1)
    s.insertOpening(5)
    s.update(windows: [5,1,2,3,4], focused: 5)
    #expect(s.order == [1,5,2,3,4])
    let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let sizes = Dictionary(uniqueKeysWithValues: s.order.map { ($0, CGSize.zero) })
    let frames = s.allFrames(in: area, minimums: sizes, focus: 5)
    #expect(s.offset == 1274)
    #expect(frames[5]?.minX == 1286)
    s.update(windows: [1,2,3,4], focused: 1)
    #expect(s.order == [1,2,3,4])
    #expect(s.allFrames(in: area, minimums: sizes, focus: 1)[1]?.width == 2536)
}

@Test func openingBesideTabbedColumnKeepsTheGroupIntact() {
    var s = Strip()
    s.update(windows: [1,2,3], focused: 2)
    _ = s.navigate(.moveLeft, from: 2)
    _ = s.navigate(.toggleTabs, from: 2)
    s.insertOpening(4)
    s.insertOpening(4)
    s.insertOpening(3)
    #expect(s.order == [1,2,4,3])
    #expect(s.tabGroups.first?.selected == 2)
    #expect(s.tabGroups.first?.ids == [1,2])
}
