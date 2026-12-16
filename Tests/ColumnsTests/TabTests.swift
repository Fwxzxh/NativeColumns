import Columns
import Foundation
import Testing

private let area = CGRect(x: 0, y: 30, width: 2000, height: 1100)
private let minimums: [UInt32: CGSize] = [1: .zero, 2: .zero, 3: .zero, 4: .zero]

private func stack() -> Strip {
    var strip = Strip()
    strip.update(windows: [1,2,3], focused: 3)
    _ = strip.navigate(.moveLeft, from: 3)
    _ = strip.navigate(.taller, from: 3)
    return strip
}

@Test func tabsKeepGeometryAndRecoverFit() {
    var s = stack()
    let fit = s.allFrames(in: area, minimums: minimums, focus: 3)
    #expect(s.navigate(.toggleTabs, from: 1) == nil)
    #expect(s.navigate(.toggleTabs, from: 3) == 3)
    let tabs = s.allFrames(in: area, minimums: minimums, focus: 3)
    #expect(tabs[1] == fit[1])
    #expect(tabs[2] == tabs[3])
    #expect(tabs[3]?.height == area.height - 24 - Strip.tabInset)
    #expect(s.navigate(.shorter, from: 3) == nil)
    for _ in 0..<100 {
        #expect(s.navigate(.up, from: 3) == 2)
        #expect(s.allFrames(in: area, minimums: minimums, focus: 2) == tabs)
        #expect(s.navigate(.down, from: 2) == 3)
    }
    #expect(s.navigate(.toggleTabs, from: 3) == 3)
    #expect(s.allFrames(in: area, minimums: minimums, focus: 3) == fit)
}

@Test func tabsFollowExternalFocusAndRestoreAfterRestart() throws {
    var s = stack()
    _ = s.navigate(.toggleTabs, from: 3)
    s.update(windows: [2,3,1], focused: 2)
    _ = s.navigate(.left, from: 2)
    let members = s.order.map { SavedWindow(space: 4, id: $0, pid: 8, launch: Date(), frame: area) }
    let data = try JSONEncoder().encode(LayoutSnapshot(s, members: members))
    var next = try #require(JSONDecoder().decode(LayoutSnapshot.self, from: data).recall(members))
    #expect(next.navigate(.right, from: 1) == 2)
    #expect(next.tabGroups.first?.selected == 2)
    #expect(next.diagram().tabMode(for: 2) == true)
    #expect(next.diagram().tabMode(for: 1) == nil)
    next.update(windows: [1,3], focused: 3)
    #expect(next.tabGroups.isEmpty)
    #expect(next.allFrames(in: area, minimums: minimums, focus: 3)[3]?.height == area.height - 24)
}

@Test func tabsCanAcceptTallRowsButRespectAvailableHeight() {
    var s = stack()
    let tall = Dictionary(uniqueKeysWithValues: s.order.map { ($0, CGSize(width: 100, height: 700)) })
    #expect(s.navigate(.toggleTabs, from: 2, area: area, minimums: tall) == 2)
    #expect(s.navigate(.moveRight, from: 1, area: area, minimums: tall) == 1)
    #expect(s.tabGroups.first?.ids == [2,3,1])
    #expect(Set(s.allFrames(in: area, minimums: tall, focus: 1).values.map(\.height)) == [1036])
    _ = s.navigate(.moveLeft, from: 1)
    #expect(s.tabGroups.first?.ids == [2,3])
    #expect(s.navigate(.toggleTabs, from: 3) == 3)
    let small = CGRect(x: 0, y: 0, width: 2000, height: 740)
    #expect(s.navigate(.toggleTabs, from: 3, area: small, minimums: tall) == nil)
}

@Test func tabbedColumnSurvivesFloatingOneMember() {
    var s = stack()
    _ = s.navigate(.toggleTabs, from: 3)
    let members = s.order.map { SavedWindow(space: 4, id: $0, pid: 8, launch: Date(), frame: area) }
    var journal = Journal()
    journal.detach(members[2], from: s, live: members)
    s.update(windows: [1,2], focused: 2)
    #expect(s.tabGroups.isEmpty)
    let next = journal.reattach(members[2], to: s, live: members)
    #expect(next.tabGroups.first?.ids == [2,3])
}

@Test func tabPreviewRemembersSelectionWithoutChangingLayout() {
    var s = stack()
    _ = s.navigate(.toggleTabs, from: 3)
    let original = s.diagram()
    _ = s.navigate(.up, from: 3)
    let map = s.diagram()
    #expect(original != map)
    #expect(original.sameLayout(as: map))
    #expect(map.tabPosition(for: 2)?.index == 1)
    #expect(map.tabPosition(for: 3)?.count == 2)
    for compact in [true, false] {
        let size = compact ? CGSize(width: 22, height: 16) : map.previewSize
        let cells = map.cells(size: size, compact: compact, focus: 1)
        #expect(cells.map(\.id) == [1,2])
        #expect(cells.last?.tabs == [2,3])
        #expect(cells.last?.rect.height == size.height)
        #expect(map.cells(size: size, compact: compact, focus: 3).last?.id == 3)
    }
    _ = s.navigate(.toggleTabs, from: 2)
    #expect(s.diagram().cells(size: map.previewSize, compact: false, focus: 2).count == 3)
}

@Test func menuTabsKeepViewportAndAllTargets() {
    var s = stack()
    for id: UInt32 in 4...9 {
        s.update(windows: s.order + [id], focused: id)
        _ = s.navigate(.moveLeft, from: id)
    }
    _ = s.navigate(.toggleTabs, from: 9)
    _ = s.navigate(.fullWidth, from: 1)
    let frames = s.allFrames(in: area, minimums: Dictionary(uniqueKeysWithValues: s.order.map { ($0, CGSize.zero) }), focus: 9)
    let map = s.diagram(frames: frames, viewport: area.insetBy(dx: 12, dy: 12))
    let cells = map.cells(size: map.previewSize, compact: false, focus: 9)
    #expect(cells.last?.tabs == Array(2...9))
    #expect(map.previewSize.height < 180)
    #expect(map.viewport(in: cells)?.upperBound == map.previewSize.width)
}
