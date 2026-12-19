
import Testing
@testable import Preview

private func activity(moving: Bool = false, switching: Bool = false, animating: Bool = false,
                      handoff: Bool = false, focus: Bool = false, layout: Bool = false,
                      scan: Bool = false, returnFocus: Bool = false) -> RuntimeActivity {
    RuntimeActivity(movingWindow: moving, switchingSpace: switching, animating: animating, pendingHandoff: handoff,
                    focus: focus, layout: layout, scan: scan, returnFocus: returnFocus)
}

@Test func transitionsBlockActionsButMouseInputDoesNotChangeReportedActivity() {
    for state in [activity(moving: true), activity(switching: true)] {
        #expect(state.busy)
        #expect(!state.allowsAction(mousePressed: false))
    }
    let idle = activity()
    #expect(!idle.busy)
    #expect(!idle.animating)
    #expect(idle.allowsAction(mousePressed: false))
    #expect(!idle.allowsAction(mousePressed: true))
}

@Test func animationIsReportedSeparatelyFromHandoff() {
    let scrolling = activity(animating: true)
    #expect(scrolling.animating)
    #expect(!scrolling.busy)
    #expect(scrolling.allowsAction(mousePressed: false))
    let handoff = activity(handoff: true)
    #expect(handoff.busy)
    #expect(handoff.allowsAction(mousePressed: false))
}

@Test func pendingUpdatesReportBusyWithoutBlockingActions() {
    for state in [activity(focus: true), activity(layout: true), activity(scan: true), activity(returnFocus: true)] {
        #expect(state.busy)
        #expect(state.allowsAction(mousePressed: false))
    }

}
