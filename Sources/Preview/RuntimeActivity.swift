
struct RuntimeActivity: Sendable {
    let animating: Bool
    private let transitioning: Bool
    private let pendingWork: Bool

    init(movingWindow: Bool, switchingSpace: Bool, animating: Bool, pendingHandoff: Bool,
         focus: Bool, layout: Bool, scan: Bool, returnFocus: Bool) {
        self.animating = animating
        transitioning = movingWindow || switchingSpace
        pendingWork = pendingHandoff || focus || layout || scan || returnFocus
    }

    // LayoutPort reports animation separately; a pending update need not block an explicit action.
    var busy: Bool { transitioning || pendingWork }

    func allowsAction(mousePressed: Bool) -> Bool {
        !transitioning && !mousePressed
    }
}
