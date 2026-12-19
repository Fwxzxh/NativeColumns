import Dispatch

struct RuntimeActivity: Sendable {
    let animating: Bool
    private let transitioning: Bool
    private let pendingWork: Bool

    init(movingWindow: Bool, switchingSpace: Bool, animating: Bool, pendingHandoff: Bool,
         focus: DispatchWorkItem?, layout: DispatchWorkItem?, scan: DispatchWorkItem?, returnFocus: DispatchWorkItem?) {
        self.animating = animating
        transitioning = movingWindow || switchingSpace
        pendingWork = pendingHandoff || focus?.isCancelled == false || layout?.isCancelled == false
            || scan?.isCancelled == false || returnFocus?.isCancelled == false
    }

    // LayoutPort reports animation separately; a pending update need not block an explicit action.
    var busy: Bool { transitioning || pendingWork }

    func allowsAction(mousePressed: Bool) -> Bool {
        !transitioning && !mousePressed
    }
}
