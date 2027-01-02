import AppKit
import Columns
import Testing
@testable import Preview

private func glyph(_ focus: UInt32, offset: CGFloat = 0, tabs: Bool = false, compact: Bool = false) -> MenuGlyph {
    var strip = Strip()
    strip.update(windows: [1,2,3], focused: 1)
    if tabs {
        _ = strip.navigate(.moveLeft, from: 2)
        _ = strip.navigate(.toggleTabs, from: 2)
    }
    let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
    let frames: [UInt32:CGRect] = [
        1: CGRect(x: -offset, y: 0, width: 600, height: 800),
        2: CGRect(x: 600-offset, y: 0, width: 1200, height: 800),
        3: CGRect(x: 1800-offset, y: 0, width: 600, height: 800)]
    return MenuGlyph(diagram: strip.diagram(frames: frames, viewport: screen),
                     focus: focus, trusted: true, available: true, compact: compact)
}

@Test func menuFocusAndViewportMoveIndependently() throws {
    let a = try #require(glyph(1).pose)
    let b = try #require(glyph(2, offset: 600).pose)
    let start = try #require(a.focus)
    let end = try #require(b.focus)
    let mid = a.toward(b, focusProgress: 0.5, viewportProgress: 0.25)
    let box = try #require(mid.focus)
    #expect(box.midX == (start.midX + end.midX) / 2)
    #expect(box.width > start.width && box.width < end.width)
    let left = try #require(a.marker)
    let right = try #require(b.marker)
    let marker = try #require(mid.marker)
    #expect(marker.minX == left.minX * 0.75 + right.minX * 0.25)
    #expect(marker.maxX == left.maxX * 0.75 + right.maxX * 0.25)
    #expect(mid.toward(a, focusProgress: 0, viewportProgress: 0) == mid)
    #expect(mid.toward(a, focusProgress: 1, viewportProgress: 1) == a)
    #expect(glyph(1, compact: true).pose?.marker == nil)
}

@Test func menuTabMovesInsideStationaryCell() throws {
    let a = try #require(glyph(1, tabs: true).pose)
    let b = try #require(glyph(2, tabs: true).pose)
    let mid = a.toward(b, focusProgress: 0.5, viewportProgress: 1)
    #expect(a.focus == b.focus)
    let left = try #require(a.thumbs[1])
    let right = try #require(b.thumbs[1])
    let moving = try #require(mid.thumbs[1])
    #expect(left.midX < moving.midX && moving.midX < right.midX)
    #expect(moving.maxY < (mid.focus?.minY ?? 0))
}

@Test func menuTimingDecodesPriorPreferencesAndValidatesControls() throws {
    let old = #"{"delayMS":120,"slideMS":365,"rollDelayMS":80,"rollMS":200,"braking":0.42}"#
    let decoded = try JSONDecoder().decode(MenuTiming.self, from: Data(old.utf8))
    #expect(decoded.delayMS == 120 && decoded.focusMS == nil && decoded.viewportMS == nil)
    let legacy = #"{"delayMS":120,"slideMS":365,"rollDelayMS":80,"rollMS":200,"braking":0.42,"focusMS":180,"viewportMS":100,"focusCurve":"smooth"}"#
    let saved = try JSONDecoder().decode(MenuTiming.self, from: Data(legacy.utf8))
    #expect(saved.slideMS == 365 && saved.focusMS == 180 && saved.viewportMS == 100 && saved.focusCurve == "smooth")
    let server = AgentServer(readOnly: false)
    #expect(server.arguments("appearance_set", ["slideMS":"365"]) != nil)
    for (key, value) in ["focusMS":"180", "viewportMS":"0", "focusCurve":"smooth"] {
        #expect(!LiveSettings.fields.contains(key))
        #expect(server.arguments("appearance_set", [key:value]) == nil)
    }
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func menuFocusReversesAtDisplayedPosition() async throws {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: 78)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    let animator = MenuFocus()
    let a = glyph(1), b = glyph(2, offset: 600)
    func show(_ a: MenuGlyph, _ b: MenuGlyph, _ style: MotionStyle) {
        animator.move(button, from: a, to: b, timing: MenuTiming(focusMS: 350), style: style, speed: 1, following: true)
    }
    show(a,b,.native)
    animator.scrollProgress(0.45)
    try await Task.sleep(for: .milliseconds(110))
    let mid = try #require(animator.shown)
    #expect(mid != a.pose && mid != b.pose)
    show(b,a,.native)
    #expect(animator.shown == mid)
    animator.scrollProgress(1)
    try await Task.sleep(for: .milliseconds(450))
    #expect(animator.shown == nil)
    show(a,b,.instant)
    #expect(animator.shown == nil)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func menuIndicatorsFollowColumnTimingAndCancelOnScratchpad() async throws {
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: 78)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    button.wantsLayer = true
    button.imagePosition = .imageTrailing
    let animator = MenuAnimator()
    let space = SpaceInfo(id: 1, key: "test", number: 1, current: true)
    let a = glyph(1), b = glyph(2, offset: 600)
    let timing = Timing(style: .smooth, distance: 1500)
    func show(_ old: MenuGlyph?, _ new: MenuGlyph, reduce: Bool = false) {
        animator.update(button, image: new.image(), title: "1 ", previous: space, current: space,
                        layoutChanged: false, style: .smooth, speed: 1, reduceMotion: reduce,
                        floating: false, fromGlyph: old, toGlyph: new, scrollTiming: timing)
    }
    func moving() -> [CALayer] {
        button.layer?.sublayers?.filter { $0.animation(forKey: "position") is CAKeyframeAnimation } ?? []
    }
    show(nil, a)
    try await Task.sleep(for: .milliseconds(80))
    show(a, b)
    #expect(moving().count == 2)
    #expect(moving().allSatisfy { $0.animation(forKey: "position")?.duration == timing.duration })
    try await Task.sleep(for: .milliseconds(90))
    show(b, a)
    #expect(moving().count == 2)
    #expect(button.title == "1 ")
    try await Task.sleep(for: .milliseconds(420))
    #expect(button.image !== animator.image)
    let outlines = button.image
    animator.scrollEnded()
    show(a, b)
    #expect(button.image === outlines)
    animator.scrollEnded()
    try await Task.sleep(for: .milliseconds(560))
    #expect(button.image === animator.image)
    show(a, b, reduce: true)
    #expect(moving().isEmpty)
    show(b, a)
    animator.setScratchpadVisibility(1, on: button)
    #expect(moving().isEmpty)
    let icon = button.image
    try await Task.sleep(for: .milliseconds(420))
    #expect(button.image === icon)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func focusRedirectsInsideLandingWithoutRestartingTheRoll() async throws {
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: 92)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    button.wantsLayer = true
    button.imagePosition = .imageTrailing
    let animator = MenuAnimator()
    let timing = Timing(style: .native, distance: -1200, velocity: 3600)
    var previous: SpaceInfo?
    var old: MenuGlyph?
    func show(_ n: Int, _ glyph: MenuGlyph, scrolling: Bool = true) {
        let space = SpaceInfo(id: UInt64(n), key: "test", number: n, current: true)
        animator.update(button, image: glyph.image(), title: MenuGlyph.spaceTitle(n),
                        previous: previous, current: space, layoutChanged: false,
                        style: .native, speed: 1, reduceMotion: false, floating: false,
                        fromGlyph: old, toGlyph: glyph, scrollTiming: scrolling ? timing : nil)
        old = glyph
        previous = space
    }
    let a = glyph(1), b = glyph(2, offset: 600)
    show(1, a)
    try await Task.sleep(for: .milliseconds(80))
    show(4, a)
    try await Task.sleep(for: .milliseconds(110))
    let card = try #require(button.layer?.sublayers?.last?.sublayers?.first?.sublayers?.first)
    let tile = try #require(card.sublayers?.first?.sublayers?.last)
    let digit = try #require(card.sublayers?.last?.sublayers?.last)
    try await waitForMenuSlide(tile)
    let start = try #require(digit.animation(forKey: "position.y")?.beginTime)
    func pixels(_ layer: CALayer) throws -> [Int] {
        let contents = try #require(layer.contents)
        let bitmap = contents as! CGImage
        let rep = NSBitmapImageRep(cgImage: bitmap)
        // Compare only the diagram crop. AppKit rasterizes the title separately.
        let left = Int((layer.contentsRect.minX * CGFloat(rep.pixelsWide)).rounded())
        return (left..<rep.pixelsWide).map { x in
            (0..<rep.pixelsHigh).filter { y in (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.25 }.count
        }
    }
    let complete = try pixels(tile)
    show(4, b, scrolling: false)
    #expect(tile.sublayers?.isEmpty != false)
    show(4, a, scrolling: false)
    show(4, b)
    #expect(digit.animation(forKey: "position.y")?.beginTime == start)
    let indicators = try #require(tile.sublayers)
    #expect(indicators.count == 2)
    let shift = try #require(indicators.first?.animation(forKey: "position") as? CAKeyframeAnimation)
    let points = try #require(shift.values as? [NSValue])
    let x = points.map { $0.pointValue.x }
    let fraction = (x[16] - x[0]) / (x[32] - x[0])
    #expect(abs(fraction - timing.columnSample(at: timing.duration / 2).progress) < 0.001)
    try await Task.sleep(for: .milliseconds(50))
    show(4, a)
    #expect(tile.sublayers?.count == 2)
    show(1, a)
    #expect(card.superlayer == nil)
    let back = try #require(button.layer?.sublayers?.last?.sublayers?.first?.sublayers?.first)
    let outgoing = try #require(back.sublayers?.first?.sublayers?.first)
    let source = try pixels(outgoing)
    #expect(source.count == complete.count)
    #expect(complete.contains { $0 > 0 })
    // Allow edge antialiasing on rounded corners.
    #expect(zip(source, complete).allSatisfy { abs($0 - $1) <= 2 })
    try await Task.sleep(for: .milliseconds(1150))
    #expect(button.title == "1 ")
    #expect(button.image === animator.image)
}
