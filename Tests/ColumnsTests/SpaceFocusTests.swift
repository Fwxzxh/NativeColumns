import Columns
import Foundation
import Testing

private func window(_ id: UInt32, space: UInt64 = 1, pid: Int32 = 10, launch: Double = 1) -> SavedWindow {
    SavedWindow(space: space, id: id, pid: pid, launch: Date(timeIntervalSince1970: launch), frame: .zero)
}

@Test func vanishedPiPReturnsToLastManagedWindowInDestinationSpace() {
    var focus = SpaceFocus()
    focus.remember(window(1))
    focus.remember(window(2))
    focus.remember(window(3, space: 4))
    let live = [window(1), window(2)]
    #expect(focus.recovery(in: 1, live: live, focused: 99, visible: [1, 2]) == window(2))
    #expect(focus.recovery(in: 1, live: live, focused: nil, visible: [1, 2]) == window(2))
    #expect(focus.preferred(in: 4, live: [window(3, space: 4)]) == window(3, space: 4))
}

@Test func returnRespectsRealFocusEvenOutsideTiling() {
    var focus = SpaceFocus()
    focus.remember(window(2))
    for id: UInt32 in [1, 2, 99] {
        #expect(focus.recovery(in: 1, live: [window(1), window(2)], focused: id, visible: [1, 2, 99]) == nil)
    }
}

@Test func returnRejectsStaleAndHiddenTargetsAndClearsOnRestore() {
    var focus = SpaceFocus()
    focus.remember(window(2))
    for other in [window(1), window(2, space: 4), window(2, pid: 11), window(2, launch: 2)] {
        #expect(focus.preferred(in: 1, live: [other]) == nil)
    }
    #expect(focus.recovery(in: 1, live: [window(2)], focused: nil, visible: []) == nil)
    focus.clear(1)
    #expect(focus.preferred(in: 1, live: [window(2)]) == nil)
}
