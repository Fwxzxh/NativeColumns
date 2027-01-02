import AppKit
import Testing
@testable import Preview

@Test func spaceOutlineWaitsForLayoutAndFadesOnce() {
    var state = SpaceOutline()
    #expect(state.draw(at: 0) == .normal)
    state.begin()
    #expect(state.draw(at: 0.05) == .waiting)
    state.ready(at: 0.2)
    #expect(state.draw(at: 0.38) == .arrival)
    #expect(state.draw(at: 0.42) == .normal)
    state.ready(at: 0.5)
    #expect(state.draw(at: 0.51) == .normal)
}

@Test func spaceOutlineDropsStaleArrivals() {
    var state = SpaceOutline()
    state.begin()
    state.ready(at: 1)
    state.begin()
    #expect(state.draw(at: 1.1) == .waiting)
    state.ready(at: 1.2)
    #expect(state.draw(at: 2) == .normal)
}

@MainActor @Test func spaceFadeUsesOpacityWithoutChangingStrokeGeometry() throws {
    let view = OutlineView(frame: CGRect(x: 0, y: 0, width: 500, height: 400))
    view.render(size: view.bounds.size, scale: 2, radii: [12,12,12,12],
                thickness: 3, continuous: true, color: NSColor.systemBlue.cgColor)
    let artwork = try #require(view.layer?.sublayers?.first)
    let ring = try #require(artwork.sublayers?.first?.sublayers?.first)
    for (leaving, sliding, duration) in [(true, false, 0.09), (false, false, 0.16), (true, true, 0.075)] {
        view.fade(leaving: leaving, speed: 1, sliding: sliding)
        let fade = try #require(artwork.animation(forKey: "spaceFade") as? CABasicAnimation)
        #expect(fade.keyPath == "opacity")
        #expect(fade.duration == duration)
        #expect(fade.isRemovedOnCompletion == !leaving)
        #expect(ring.borderWidth == 3)
        #expect(artwork.bounds.size == view.bounds.size)
    }
    view.cancelSpaceFade()
    #expect(artwork.animation(forKey: "spaceFade") == nil)
}
