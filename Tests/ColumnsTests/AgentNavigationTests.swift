import Foundation
import Testing
import Columns

@Test func semanticTargetsFollowColumnsAndTabsWithoutMutation() throws {
    var s = Strip()
    s.update(windows: [1,2,3,4], focused: 4)
    let box = CGRect(x: 0, y: 0, width: 2000, height: 1200)
    let min: [UInt32: CGSize] = [1:.zero,2:.zero,3:.zero,4:.zero]
    let tabs = try #require(s.arranging(.group(4,3,tabs: true), box: box, gap: 16, minimums: min))
    #expect(tabs.destination(.right, from: 2) == 4)
    #expect(tabs.destination(.left, from: 1) == nil)
    #expect(tabs.destination(.nextTab, from: 4) == 3)
    #expect(tabs.destination(.previousTab, from: 3) == 4)
    #expect(tabs.destination(.nextTab, from: 1) == nil)
    #expect(tabs.window(column: 3, tab: 1, row: nil) == 3)
    #expect(tabs.window(column: 3, tab: nil, row: 1) == nil)
    #expect(tabs.window(column: 3, tab: nil, row: nil) == 4)
    #expect(tabs.window(column: 3, tab: 0, row: nil) == nil)
    #expect(tabs.window(column: 0, tab: nil, row: nil) == nil)
    #expect(tabs.current == 4)
    let rows = try #require(s.arranging(.group(4,3,tabs: false), box: box, gap: 16, minimums: min))
    #expect(rows.destination(.up, from: 4) == 3)
    #expect(rows.window(column: 3, tab: nil, row: 2) == 4)
    #expect(rows.window(column: 3, tab: 2, row: nil) == nil)
}

@Test func exposureExcludesLipsTabsAndForegroundWindows() {
    let area = CGRect(x: 0, y: 0, width: 500, height: 400)
    func inspect(_ frame: CGRect, _ blockers: [CGRect] = [], active: Bool = true, hidden: Bool = false)
        -> (WindowExposure, CGPoint?) {
        WindowExposure.measure(frame: frame, area: area, active: active, hidden: hidden, blockers: blockers)
    }
    #expect(inspect(area).0 == .full)
    #expect(inspect(area, hidden: true).1 == nil)
    #expect(inspect(area, active: false).0 == .inactiveSpace)
    #expect(inspect(area.offsetBy(dx: 495, dy: 0)).0 == .offscreen)
    #expect(inspect(area.offsetBy(dx: -350, dy: 0)).0 == .partial)
    #expect(inspect(area, [area]).0 == .covered)
    #expect(inspect(area, [area]).1 == nil)
    let center = area.insetBy(dx: 150, dy: 0)
    let point = inspect(area, [center]).1
    #expect(point.map { !center.contains($0) } == true)
}

@Test func settlementNeedsStableFocusAndActualProjectedGeometry() {
    let area = CGRect(x: 0, y: 0, width: 1500, height: 900)
    let target = CGRect(x: -900, y: 10, width: 800, height: 880)
    let actual = target.offsetBy(dx: 105, dy: 0)
    var state = LayoutStability()
    func sample(_ time: Double, _ frame: CGRect, focus: UInt32 = 2, busy: Bool = false, valid: Bool = true) -> Bool {
        state.sample(at: time, busy: busy, focus: focus, validFocus: valid, frames: [1:frame],
                     targets: [1:target], area: area)
    }
    #expect(!sample(0, actual))
    #expect(!sample(0.05, actual))
    #expect(!sample(0.2, actual, busy: true))
    #expect(!sample(0.4, actual))
    #expect(!sample(0.6, actual, focus: 3))
    #expect(!sample(0.8, actual, valid: false))
    #expect(!sample(1, actual.offsetBy(dx: 10, dy: 0)))
    #expect(!sample(1.5, actual))
    #expect(sample(1.65, actual))
    let missing = state.sample(at: 2, busy: false, focus: 2, validFocus: true, frames: [:],
                          targets: [1:target], area: area)
    #expect(!missing)
}
