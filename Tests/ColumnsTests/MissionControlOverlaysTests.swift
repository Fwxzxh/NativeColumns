import AppKit
import Testing
@testable import Preview

private func layer(_ level: Int, pid: pid_t = 1, width: CGFloat = 1800) -> [String: Any] {
    ["kCGWindowLayer": level, "kCGWindowOwnerPID": pid,
     "kCGWindowBounds": CGRect(x: 0, y: 0, width: width, height: level == 14 ? 134 : 1169).dictionaryRepresentation]
}

private extension MissionControlOverlays {
    mutating func hide(_ rows: [[String: Any]], _ now: Double) -> Bool {
        shouldHideBorder(rows: rows, screen: CGSize(width: 1800, height: 1169), now: now) {
            [1: "com.apple.WindowManager", 2: "com.apple.dock"][$0]
        }
    }
}

@Test func missionControlRestoresBorderBeforeTabs() {
    var state = MissionControlOverlays()
    #expect(state.hide([layer(19), layer(14)], 0) == true)
    #expect(state.hide([layer(14)], 1) == true)
    #expect(state.hide([layer(20, pid: 2)], 1.2) == false)
    #expect(state.finishing && state.suspended)
    #expect(state.retryDelay <= 0.017)
    #expect(state.hide([], 1.3) == false)
    #expect(!state.finishing && !state.suspended)
    #expect(state.hide([], 1.36) == false)
}

@Test func missionControlReentryCancelsRelease() {
    var state = MissionControlOverlays()
    #expect(state.hide([layer(19)], 0) == true)
    #expect(state.hide([], 0.2) == true)
    #expect(state.hide([layer(14)], 0.23) == true)
    #expect(state.hide([], 0.4) == true)
    #expect(state.hide([], 0.416) == false)
}

@Test func normalFocusNeverWaitsForDockOrOtherApps() {
    var state = MissionControlOverlays()
    #expect(state.hide([layer(20, pid: 2), layer(19, pid: 3), layer(14, width: 600)], 0) == false)
    #expect(state.hide([], 0.01) == false)
}

@Test func renewedOverviewCancelsFastExit() {
    var state = MissionControlOverlays()
    #expect(state.hide([layer(14)], 0) == true)
    #expect(state.hide([layer(20, pid: 2)], 1) == false)
    #expect(state.hide([layer(19)], 1.01) == true)
    #expect(!state.finishing)
    #expect(state.retryDelay == 0.055)
    #expect(state.hide([], 1.02) == true)
    #expect(state.hide([], 1.036) == false)
}

@Test func backdropBehindOverviewDoesNotRevealBorder() {
    var state = MissionControlOverlays()
    let dock = layer(20, pid: 2)
    #expect(state.hide([dock, layer(19), layer(14)], 0) == true)
    #expect(state.hide([dock, layer(14)], 1) == true)
    #expect(state.hide([dock], 1.1) == false)
    #expect(state.hide([dock], 1.12) == false)
    #expect(state.hide([dock, layer(19)], 1.14) == true)
}

@Test func missionPathTracksScaleTranslationAndReversal() {
    var path = MissionPath()
    let end = CGRect(x: 12, y: 43, width: 1000, height: 800)
    let small = CGAffineTransform(a: 2, b: 0, c: 0, d: 2, tx: -400, ty: -300)
    let middle = CGAffineTransform(a: 1.25, b: 0, c: 0, d: 1.25, tx: -125, ty: -100)
    let start = path.sample(small, destination: end)
    #expect(start == nil)
    let frame = path.sample(middle, destination: end)
    #expect(frame == CGRect(x: 100, y: 80, width: 800, height: 640))
    let reversed = path.sample(small, destination: end)
    #expect(reversed == nil)
    let invalid = path.sample(CGAffineTransform(scaleX: 0, y: 0), destination: end)
    #expect(invalid == nil)
}

@Test func missionOutlineFadesOnlyNearLanding() {
    let end = CGRect(x: 12, y: 43, width: 1000, height: 800)
    func opacity(_ remaining: CGFloat) -> CGFloat {
        MissionPath.opacity(frame: end.offsetBy(dx: -remaining, dy: 0), destination: end)
    }
    #expect(opacity(300) == 0)
    #expect(opacity(24) == 0)
    #expect(opacity(12) > 0 && opacity(12) < 0.3)
    #expect(opacity(6) > 0.5 && opacity(6) < opacity(2))
    #expect(opacity(1) == 1)
    #expect(opacity(0) == 1)
    let resized = CGRect(x: 24, y: 43, width: 1012, height: 800)
    #expect(MissionPath.opacity(frame: resized, destination: end) == 0)
}

@Test func reversingNearLandingFadesInsteadOfBlinking() {
    var path = MissionPath()
    let end = CGRect(x: 0, y: 0, width: 1000, height: 800)
    func sample(_ offset: CGFloat) -> CGFloat {
        guard let frame = path.sample(CGAffineTransform(translationX: -offset, y: 0), destination: end) else { return 0 }
        return MissionPath.opacity(frame: frame, destination: end)
    }
    #expect(sample(50) == 0)
    let near = sample(4)
    let reversed = sample(8)
    #expect(near > reversed && reversed > 0)
    #expect(sample(30) == 0)
}

@Test func landingCanvasKeepsMarginsAndFlipsVerticalMotion() {
    let end = CGRect(x: 12, y: 43, width: 1000, height: 800)
    let base = CGRect(x: 24, y: 24, width: 1006, height: 806)
    let moving = CGRect(x: 22, y: 46, width: 984, height: 790)
    #expect(MissionPath.localBounds(frame: moving, destination: end, base: base)
            == CGRect(x: 34, y: 31, width: 990, height: 796))
    #expect(MissionPath.localBounds(frame: end, destination: end, base: base) == base)
}

@MainActor @Test func landingUsesOneCanvasAndOnlyAnimatesOpacity() throws {
    let canvas = CGRect(x: 0, y: 0, width: 1054, height: 854)
    let view = OutlineView(frame: canvas)
    let end = CGRect(x: 24, y: 24, width: 1006, height: 806)
    view.render(size: end.size, scale: 2, radii: [16, 16, 16, 16], thickness: 3,
                continuous: true, color: NSColor.blue.cgColor)
    let layer = try #require(view.layer?.sublayers?.first)
    view.present(end.insetBy(dx: 8, dy: 8), opacity: 0.4, first: true)
    #expect(layer.opacity == 0.4)
    #expect((layer.animation(forKey: "landing") as? CABasicAnimation)?.keyPath == "opacity")
    view.present(end, opacity: 1, first: false)
    #expect(view.frame == canvas)
    #expect(layer.frame == end)
    #expect(layer.opacity == 1)
}

@Test func entryCarriesTheExistingRingAndReversesWithoutAJump() {
    var path = MissionPath(entering: true)
    let end = CGRect(x: 0, y: 0, width: 1000, height: 800)
    func opacity(_ x: CGFloat) -> CGFloat {
        guard let rect = path.sample(CGAffineTransform(translationX: -x, y: 0), destination: end) else { return 0 }
        return MissionPath.opacity(frame: rect, destination: end, entering: path.entering)
    }
    #expect(opacity(0) == 1)
    let near = opacity(4)
    let far = opacity(12)
    #expect(near < 1 && near > far && far > 0)
    #expect(opacity(4) == near)
    #expect(opacity(24) > 0)
    #expect(opacity(120) == 0)
    #expect(!path.entering)
    #expect(opacity(300) == 0)
    #expect(opacity(12) < far)
}

@Test func lateEntryDoesNotFlashOnReducedWindow() {
    var path = MissionPath(entering: true)
    let frame = path.sample(CGAffineTransform(scaleX: 2, y: 2),
                            destination: CGRect(x: 0, y: 0, width: 1000, height: 800))
    #expect(frame == nil)
    #expect(!path.entering)
}
