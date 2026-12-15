import Columns
import Foundation
import Testing

private let area = CGRect(x: 0, y: 30, width: 2560, height: 1410)
private let sizes: [UInt32: CGSize] = [1: AppSizeConstraints.minimum("com.ardia.browser"),
                                      2: AppSizeConstraints.minimum("com.mitchellh.ghostty"),
                                      3: AppSizeConstraints.minimum("com.mitchellh.ghostty")]

@Test func moveTerminalUnderBrowserThenAboveThenRight() {
    var s = Strip()
    s.update(windows: [1,2], focused: 2)
    #expect(s.navigate(.moveLeft, from: 2, area: area, minimums: sizes) == 2)
    let pair = s.allFrames(in: area, minimums: sizes, focus: 2)
    #expect(pair[1] == CGRect(x: 12,y: 42,width: 2536,height: 687))
    #expect(pair[2] == CGRect(x: 12,y: 741,width: 2536,height: 687))
    #expect(s.navigate(.swapUp, from: 2) == 2)
    #expect(s.allFrames(in: area, minimums: sizes, focus: 2)[2] == pair[1])
    #expect(s.navigate(.moveRight, from: 2, area: area, minimums: sizes) == 2)
    #expect(s.order == [1,2])
    #expect(s.allFrames(in: area, minimums: sizes, focus: 2)[2] == CGRect(x: 1286,y: 42,width: 1262,height: 1386))
}

@Test func stackIntoNeighborAndMoveStackAsUnit() {
    var s = Strip()
    s.update(windows: [1,2,3], focused: 1)
    #expect(s.navigate(.moveLeft, from: 1, area: area, minimums: sizes) == nil)
    #expect(s.navigate(.moveRight, from: 1, area: area, minimums: sizes) == 1)
    #expect(s.order == [2,1,3])
    #expect(s.navigate(.swapRight, from: 1) == 1)
    #expect(s.order == [3,2,1])
    #expect(s.navigate(.up, from: 1) == 2)
    #expect(s.navigate(.swapUp, from: 2) == nil)
    #expect(s.navigate(.moveLeft, from: 2, area: area, minimums: sizes) == 2)
    #expect(s.allFrames(in: area, minimums: sizes, focus: 2)[2]?.height == 1386)
}

@Test func tightHeightSwapsOnlyWithShift() {
    let exact = CGRect(x: 0, y: 0, width: 1600, height: 250 + 48 + 36)
    var small = exact
    small.size.height -= 1
    var s = Strip()
    s.update(windows: [1,2], focused: 2)
    #expect(s.navigate(.groupLeft, from: 2, area: small, minimums: sizes) == nil)
    #expect(s.order == [1,2])
    #expect(s.navigate(.moveLeft, from: 2, area: small, minimums: sizes) == 2)
    #expect(s.order == [2,1])
    #expect(s.allFrames(in: small, minimums: sizes, focus: 2)[2]?.minX == 12)
    #expect(s.navigate(.moveRight, from: 2, area: exact, minimums: sizes) == 2)
    let frames = s.allFrames(in: exact, minimums: sizes, focus: 2)
    #expect(frames[1]?.height == 250)
    #expect(frames[2]?.height == 48)
}
