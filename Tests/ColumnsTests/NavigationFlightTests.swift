import Columns
import Foundation
import Testing
@testable import Preview

private func window(_ id: UInt32) -> SavedWindow {
    SavedWindow(space: 6, id: id, pid: 44, launch: .distantPast, frame: .zero)
}

@Test func rapidArrowsRetargetFromTheDestinationEvenWhenFocusLags() throws {
    var strip = Strip()
    strip.update(windows: [1, 2, 3, 4], focused: 2)
    var flight = NavigationFlight(source: window(2), destination: window(2), began: 1)
    var destinations = [UInt32]()
    for command in [Command.right, .right, .right, .right, .left, .left, .left, .left, .right] {
        let anchor = try #require(flight.anchor(focused: 2, space: 6, current: strip.current,
                                                live: { _ in true }, noClick: true))
        guard let next = strip.navigate(command, from: anchor) else { continue }
        flight = NavigationFlight(source: window(2), destination: window(next), began: 2)
        destinations.append(next)
    }
    #expect(destinations == [3, 4, 3, 2, 1, 2])
}

@Test func reversingMidSlideReturnsToSelectedRow() throws {
    var strip = Strip()
    strip.update(windows: [1, 2, 3, 4], focused: 4)
    _ = strip.navigate(.groupLeft, from: 3)
    _ = strip.navigate(.right, from: 3)
    let flight = NavigationFlight(source: window(3), destination: window(4), began: 1)
    let anchor = try #require(flight.anchor(focused: 4, space: 6, current: strip.current,
                                            live: { _ in true }, noClick: true))
    #expect(strip.navigate(.left, from: anchor) == 3)
}

@Test func retargetRejectsStaleFocusSpaceClicksAndClosedWindows() {
    let flight = NavigationFlight(source: window(1), destination: window(2), began: 1)
    func anchor(_ focus: UInt32 = 1, space: UInt64 = 6, current: UInt32 = 2,
                clicked: Bool = false, closed: UInt32? = nil) -> UInt32? {
        flight.anchor(focused: focus, space: space, current: current,
                      live: { $0.id != closed }, noClick: !clicked)
    }
    #expect(anchor(3) == nil)
    #expect(anchor(space: 7) == nil)
    #expect(anchor(current: 3) == nil)
    #expect(anchor(clicked: true) == nil)
    #expect(anchor(closed: 1) == nil)
    #expect(anchor(closed: 2) == nil)
}

@Test func navigationRequestsNativeHighRefreshRate() {
    #expect(ScrollAnimation.refreshRange(60) == nil)
    #expect(ScrollAnimation.refreshRange(0) == nil)
    for fps in [120, 165, 240] {
        let range = ScrollAnimation.refreshRange(fps)
        #expect(range?.maximum == Float(fps))
        #expect(range?.preferred == Float(fps))
    }
}

@Test func redirectStartsFromCurrentPositionWithoutWaitingForTheOldDestination() {
    let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let start = CGRect(x: 1288, y: 34, width: 1260, height: 1394)
    let outbound = ColumnPath(current: start, target: start.offsetBy(dx: -1276, dy: 0),
                              area: area, travel: -1276, interruptedX: nil)
    let current = outbound.frame(0.4)
    let reversed = ColumnPath(current: current, target: start, area: area, travel: 1276,
                              interruptedX: outbound.logicalX(0.4))
    #expect(reversed.frame(0) == current)
    #expect(reversed.frame(1) == start)
    var clock = SlideClock()
    clock.arm(event: 1, framesPerSecond: 165)
    let elapsed = clock.start(event: 1, now: 1.01, duration: 0.2)
    #expect(elapsed == 1.0 / 165)
}
