import Foundation
import Testing
@testable import Columns

private let box = CGRect(x: 0, y: 0, width: 2016, height: 1000)
private let sizes: [UInt32: CGSize] = [1:.zero, 2:.zero, 3:.zero, 4:.zero]

@Test func pairExtractsOnlyRequestedWindowsAndPreservesFocus() throws {
    var strip = Strip()
    strip.update(windows: [1,2,3,4], focused: 4)
    let stacked = try #require(strip.arranging(.group(2,1,tabs: true), box: box, gap: 16, minimums: sizes))
    var pair = try #require(stacked.arranging(.pair(3,2,width: 60), box: box, gap: 16, minimums: sizes))
    #expect(pair.order == [3,2,1,4])
    #expect(pair.current == 4)
    #expect(pair.tabGroups.isEmpty)
    let frames = pair.allFrames(in: box.insetBy(dx: -16, dy: -16), minimums: sizes, focus: 3, gap: 16)
    #expect(frames[3]?.width == 1200)
    #expect(frames[2]?.width == 800)
    #expect(frames[2]?.minX == 1216)
}

@Test func nonAdjacentSwapMovesWholeColumnsAndSplitKeepsSelection() throws {
    var strip = Strip()
    strip.update(windows: [1,2,3,4], focused: 4)
    let group = try #require(strip.arranging(.group(4,1,tabs: true), box: box, gap: 16, minimums: sizes))
    let swapped = try #require(group.arranging(.swap(1,3), box: box, gap: 16, minimums: sizes))
    #expect(swapped.order == [3,2,1,4])
    #expect(swapped.tabGroups.first?.selected == 4)
    let split = try #require(swapped.arranging(.split(4,left: true), box: box, gap: 16, minimums: sizes))
    #expect(split.order == [3,2,4,1])
    #expect(split.current == 4)
    #expect(split.columns.last?.selected == 1)
}

@Test func rejectsImpossibleRowsAndInvalidTargets() {
    var strip = Strip()
    strip.update(windows: [1,2], focused: 1)
    let tall = CGSize(width: 500, height: 550)
    for edit in [Arrangement.group(1,2,tabs: false), .split(1,left: false), .swap(1,1),
                 .pair(1,3,width: 50), .width(2,percent: 96)] {
        #expect(strip.arranging(edit, box: box, gap: 16, minimums: [1:tall,2:tall]) == nil)
    }
    #expect(strip.arranging(.group(1,2,tabs: true), box: box, gap: 16, minimums: [1:tall,2:tall]) != nil)
    #expect(strip.order == [1,2])
}

@Test func transferringBackgroundWindowDoesNotSelectAnotherTab() throws {
    var strip = Strip()
    strip.update(windows: [1,2,3,4], focused: 2)
    strip = try #require(strip.arranging(.group(2,1,tabs: true), box: box, gap: 16, minimums: sizes))
    strip.update(windows: strip.order, focused: 3)
    strip.removeForTransfer(4)
    #expect(strip.current == 3)
    #expect(strip.tabGroups.first?.selected == 2)
    strip.removeForTransfer(3)
    #expect(strip.current == 2)
}

@Test func exchangeWindowsKeepsNeighborsAndRespectsMinimumHeights() throws {
    var strip = Strip()
    strip.update(windows: [1,2,3,4], focused: 2)
    let rows = try #require(strip.arranging(.group(2,1,tabs: false), box: box, gap: 16, minimums: sizes))
    let tabs = try #require(rows.arranging(.group(4,3,tabs: true), box: box, gap: 16, minimums: sizes))
    let swap = try #require(tabs.arranging(.exchangeWindows(2,3), box: box, gap: 16, minimums: sizes))
    #expect(swap.order == [1,3,2,4])
    #expect(swap.current == 2)
    #expect(swap.tabGroups.first?.selected == 2)
    let reversed = try #require(swap.arranging(.exchangeWindows(1,3), box: box, gap: 16, minimums: sizes))
    #expect(reversed.order == [3,1,2,4])
    #expect(reversed.tabGroups.first?.selected == 2)
    var tall = sizes
    tall[3] = CGSize(width: 200, height: 800)
    tall[1] = CGSize(width: 200, height: 300)
    #expect(tabs.arranging(.exchangeWindows(2,3), box: box, gap: 16, minimums: tall) == nil)
    #expect(tabs.arranging(.exchangeWindows(2,2), box: box, gap: 16, minimums: sizes) == nil)
}
