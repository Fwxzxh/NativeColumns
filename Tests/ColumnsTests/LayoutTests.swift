import CoreGraphics
import Foundation
import Testing
import Columns

@Test func followsFocusAndKeepsOrder() {
    var strip = Strip()
    strip.update(windows: [1,2,3], focused: 3)
    #expect(strip.first == 1)
    strip.update(windows: [3,1,2,3], focused: 1)
    #expect(strip.order == [1,2,3])
    #expect(strip.first == 0)
}
@Test func keepsSeparateSpaces() {
    var spaces: [Int: Strip] = [:]
    spaces[4, default: Strip()].update(windows: [1,2,3], focused: 3)
    spaces[6, default: Strip()].update(windows: [8], focused: 8)
    #expect(spaces[4]?.first == 1)
    #expect(spaces[6]?.order == [8])
}
@Test func geometryAndRemoval() {
    var s = Strip()
    let area = CGRect(x: -1000, y: 30, width: 1000, height: 800)
    s.update(windows: [7,8,9], focused: 9)
    let frames = s.frames(in: area, gap: 10)
    #expect(frames[8]?.minX == -990)
    #expect(frames[9]?.maxX == -10)
    s.update(windows: [9], focused: nil)
    #expect(s.frames(in: area, gap: 10)[9]?.width == 980)
    s.update(windows: [], focused: nil)
    #expect(s.frames(in: area).isEmpty)
}

@Test func scrollDoesNotPlaceWindowsOffScreen() {
    var s = Strip()
    s.update(windows: [10,20,30,40], focused: 10)
    #expect(s.navigate(.left, from: 10) == nil)
    #expect(s.navigate(.right, from: 10) == 20)
    #expect(s.navigate(.right, from: 20) == 30)
    #expect(s.visible == [20,30])
    let area = CGRect(x: 0, y: 32, width: 2559, height: 1408)
    let placements = s.placements(in: area)
    #expect(Set(placements.keys) == [20,30])
    #expect(placements.values.allSatisfy { area.contains($0) })
    #expect(s.navigate(.swapRight, from: 30) == 30)
    #expect(s.order == [10,20,40,30])
    #expect(s.visible == [40,30])
    #expect(s.navigate(.right, from: 30) == nil)
    #expect(s.navigate(.swapLeft, from: 30) == 30)
    #expect(s.order == [10,20,30,40])
}

@Test func undoKeepsFirstFrameAndRejectsReusedIDs() throws {
    var journal = Journal()
    let date = Date()
    func item(_ space: UInt64, _ pid: Int32, _ time: Date, _ x: CGFloat) -> SavedWindow {
        SavedWindow(space: space, id: 7, pid: pid, launch: time,
                    frame: CGRect(x: x, y: 10, width: 800, height: 600))
    }
    let original = item(1, 20, date, 100)
    journal.remember(original)
    journal.remember(item(1, 20, date, 200))
    let decoded = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    #expect(decoded.original(for: original) == original.frame)
    #expect(decoded.original(for: item(2, 20, date, 200)) == nil)
    #expect(decoded.original(for: item(1, 21, date, 200)) == nil)
    #expect(decoded.original(for: item(1, 20, date.addingTimeInterval(1), 200)) == nil)
    journal.forget(original)
    #expect(journal.entries.isEmpty)
}

@Test func outlineConvertsWindowServerCoordinates() {
    let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let frame = CGRect(x: 12, y: 42, width: 1262, height: 1386)
    #expect(OutlineGeometry.bounds(frame, screen: screen, width: 3) == CGRect(x: 9, y: 9, width: 1268, height: 1392))
    #expect(OutlineGeometry.bounds(screen, screen: screen, width: 3) == screen.insetBy(dx: -3, dy: -3))
    #expect(OutlineGeometry.bounds(frame.offsetBy(dx: 2560, dy: 0), screen: screen, width: 3) == nil)
}

@Test func resumeByPositionEvenWhenRightIsFrontmost() {
    let area = CGRect(x: 0, y: 30, width: 2560, height: 1410)
    let launch = Date()
    func window(_ id: UInt32, _ x: CGFloat) -> SavedWindow {
        SavedWindow(space: 4, id: id, pid: 30, launch: launch,
                    frame: CGRect(x: x, y: 42, width: 1262, height: 1386))
    }
    var journal = Journal()
    journal.remember(window(1, 400))
    journal.remember(window(2, 800))
    let left = window(1, 12), right = window(2, 1286)
    var strip = journal.resume([right, left, window(3, 0)], in: area)
    #expect(strip?.visible == [1,2])
    #expect(strip?.navigate(.left, from: 2) == 1)
    #expect(strip?.navigate(.right, from: 1) == 2)
    #expect(journal.resume([left, window(2, 1200)], in: area) == nil)
    #expect(journal.resume([left, window(3, 1286)], in: area) == nil)
    #expect(journal.resume([left], in: area) == nil)
}
