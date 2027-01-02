import Columns
import AppKit
import Testing
@testable import Preview

@Test func statusDiagramFollowsMissionControlOrder() {
    func space(_ id: UInt64, _ number: Int) -> SpaceInfo {
        SpaceInfo(id: id, key: String(id), number: number, current: true)
    }
    let one = space(82, 1), four = space(7, 4)
    #expect(MenuSlide(previous: one, current: four) == .fromRight)
    #expect(MenuSlide(previous: four, current: one) == .fromLeft)
    #expect(MenuSlide(previous: nil, current: four) == nil)
    #expect(MenuSlide(previous: one, current: space(82, 2)) == nil)
    #expect(MenuSlide(previous: four, current: four) == nil)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func statusButtonRetargetsInFlight() async throws {
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    button.wantsLayer = true
    button.imagePosition = .imageTrailing
    button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    let animator = MenuAnimator()
    animator.motion = MenuMotion(diagramMS: 350, unified: false)
    var previous: SpaceInfo?
    func show(_ number: Int, style: MotionStyle = .native, reduce: Bool = false) {
        let space = SpaceInfo(id: UInt64(number), key: "test", number: number, current: true)
        animator.update(button, image: FloatingMap.image(nil, compact: false, previousWidth: number == 1 ? 32 : 56),
                        title: MenuGlyph.spaceTitle(number), previous: previous, current: space, layoutChanged: true,
                        style: style, speed: 1, reduceMotion: reduce, floating: true)
        previous = space
    }
    func visiblePixels() throws -> Int {
        let rep = try #require(button.bitmapImageRepForCachingDisplay(in: button.bounds))
        button.cacheDisplay(in: button.bounds, to: rep)
        var count = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                count += 1
            }
        }
        return count
    }
    show(1)
    try await Task.sleep(for: .milliseconds(100))
    #expect(try visiblePixels() > 0)
    show(4)
    #expect(button.title.isEmpty)
    let viewport = try #require(button.layer?.sublayers?.last)
    let diagram = try #require(viewport.sublayers?.first)
    let number = try #require(viewport.sublayers?.last)
    let outgoing = try #require(diagram.sublayers?.first)
    let incoming = try #require(diagram.sublayers?.last)
    let digit = try #require(number.sublayers?.last)
    #expect(number.frame.maxX == diagram.frame.minX)
    #expect(incoming.animation(forKey: "position.x")?.duration == 0.35)
    #expect(incoming.animation(forKey: "position.y") == nil)
    #expect(digit.animation(forKey: "position.x") == nil)
    let roll = try #require(digit.animation(forKey: "position.y") as? CABasicAnimation)
    #expect(roll.duration == 0.39)
    #expect(number.bounds.height == 16)
    let curve = try #require(roll.timingFunction)
    var entry: [Float] = [0, 0]
    curve.getControlPoint(at: 1, values: &entry)
    #expect(entry[1] < entry[0])
    #expect(try #require(roll.fromValue as? Double) > digit.position.y)
    #expect(outgoing.contents != nil && incoming.contents != nil)
    #expect(outgoing.transform.m11 < 1)
    #expect(incoming.transform.m11 == 1)
    try await Task.sleep(for: .milliseconds(140))
    viewport.isHidden = true
    #expect(try visiblePixels() == 0)
    #expect(button.intrinsicContentSize.width == viewport.bounds.width)
    show(4)
    #expect(try visiblePixels() == 0)
    viewport.isHidden = false
    #expect(diagram.sublayers?.count == 2)
    let position = try #require(outgoing.presentation()).position.x
    show(1)
    let shift = try #require(outgoing.animation(forKey: "position.x") as? CABasicAnimation)
    let reverse = try #require(number.sublayers?.first?.animation(forKey: "position.y") as? CABasicAnimation)
    #expect(try #require(reverse.fromValue as? Double) < number.bounds.midY)
    let origin = try #require(shift.fromValue as? Double)
    #expect(abs(origin - position) < 5)
    #expect(diagram.sublayers?.count == 2)
    try await Task.sleep(for: .milliseconds(500))
    #expect(button.title == animator.title)
    #expect(viewport.superlayer == nil)
    #expect(try visiblePixels() > 0)
    for number in 2...7 {
        show(number)
        try await Task.sleep(for: .milliseconds(65))
        #expect((diagram.sublayers?.count ?? 0) <= 3)
        #expect(button.title.isEmpty)
    }
    #expect(animator.title == MenuGlyph.spaceTitle(7))
    show(1, reduce: true)
    #expect(button.title == animator.title)
    show(4, style: .instant)
    #expect(button.title == animator.title)
    animator.motion = MenuMotion(diagramMS: 420, numberMS: 190, unified: false)
    show(5)
    #expect(number.sublayers?.last?.animation(forKey: "position.y")?.duration == 0.19)
    #expect(diagram.sublayers?.last?.animation(forKey: "position.x")?.duration == 0.42)
    func hidden(_ n: Int) {
        let next = SpaceInfo(id: UInt64(n), key: "test", number: n, current: true)
        animator.update(button, image: animator.image, title: "", previous: previous, current: next,
                        layoutChanged: false, style: .native, speed: 1, reduceMotion: false, floating: false)
        previous = next
    }
    hidden(5)
    #expect(viewport.superlayer == nil)
    hidden(6)
    #expect(number.sublayers?.isEmpty != false)
    #expect(diagram.sublayers?.count == 2)
    show(4, reduce: true)
}

@Test func desktopSlideRespectsStyleAndSpeed() {
    let normal = MenuSlide.duration(style: .native, speed: 1)
    #expect(normal == 0.35)
    #expect(MenuSlide.duration(style: .smooth, speed: 1) == 0.38)
    #expect(MenuSlide.duration(style: .native, speed: 0.5) == normal * 2)
    #expect(MenuSlide.duration(style: .native, speed: 1.5) < normal)
}

@MainActor @Test func floatingDesktopKeepsMenuWidthAndStartsGently() throws {
    var glyph = MenuGlyph(diagram: nil, focus: nil, trusted: true, available: true)
    #expect(glyph.floating)
    for width: CGFloat in [24, 48, 64] {
        let image = try #require(glyph.image(previousWidth: width))
        #expect(image.size.width == width)
        #expect(image.isTemplate)
        #expect(image.tiffRepresentation != nil)
    }
    glyph.compact = true
    #expect(glyph.image(previousWidth: 64)?.size.width == 22)
    let curve = try #require(MenuSlide.curve(style: .native, floating: true))
    var p: [Float] = [0,0]
    curve.getControlPoint(at: 1, values: &p)
    #expect(p[1] == 0)
    curve.getControlPoint(at: 2, values: &p)
    #expect(p[1] == 1)
}

@Test func menuSnapshotPreservesLayoutWithoutRestoringWindows() {
    var strip = Strip()
    strip.update(windows: [1, 2, 3], focused: 2)
    let snapshot = LayoutSnapshot(strip, members: [])
    let viewport = CGRect(x: 0, y: 0, width: 1800, height: 1000)
    let gap: CGFloat = 18
    let frames = strip.allFrames(in: viewport.insetBy(dx: -gap, dy: -gap), minimums: [1: .zero, 2: .zero, 3: .zero], focus: 2, gap: gap)
    let preview = snapshot.menuDiagram(viewport: viewport, gap: gap)
    #expect(preview == strip.diagram(frames: frames, viewport: viewport))
    let cells = preview.cells(size: CGSize(width: preview.barWidth, height: 16), compact: true, focus: 2)
    #expect(preview.viewport(in: cells) != nil)
    #expect(snapshot.lastFocused == 2)
    #expect(snapshot.survivingLayout([]) == nil)
}

@MainActor @Test func floatingMapKeepsDepthFocusAndScreenOffsets() throws {
    let area = CGRect(x: 100, y: 30, width: 1000, height: 500)
    let windows: [FloatingMap.Item] = [
        .init(id: 3, frame: CGRect(x: 600, y: 280, width: 500, height: 250)),
        .init(id: 2, frame: area),
        .init(id: 1, frame: CGRect(x: 100, y: 30, width: 60, height: 40))
    ]
    let map = FloatingMap(area: area, windows: windows, focus: 1)
    let cards = map.cards(in: CGRect(x: 2, y: 2, width: 24, height: 12), limit: 2)
    #expect(cards.map(\.id) == [3, 1])
    #expect(cards.first?.frame == CGRect(x: 14, y: 8, width: 12, height: 6))
    #expect(cards.last?.frame == CGRect(x: 2, y: 2, width: 5, height: 4))
    let filled = FloatingMap.image(map, compact: true, previousWidth: 64)
    let empty = FloatingMap.image(nil, compact: true, previousWidth: 64)
    #expect(filled.size == empty.size)
    let pixels = try #require(filled.tiffRepresentation)
    #expect(pixels != empty.tiffRepresentation)
}

// Run on a single display with at least one regular app window on the current desktop.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_VISIBLE_MAP"] == "1"))
func floatingMapReadsVisibleWindows() throws {
    _ = NSApplication.shared
    let area = CGDisplayBounds(CGMainDisplayID())
    let rows = try #require(CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
        as? [[String: Any]])
    // The test bundle does not run main.swift, which initializes Space membership.
    let map = FloatingMap.read(rows, area: area, focus: nil) { _ in true }
    let excluded = FloatingMap.read(rows, area: area, focus: nil) { _ in false }
    #expect(excluded.windows.isEmpty)
    #expect(!map.windows.isEmpty)
    #expect(map.windows.allSatisfy { area.contains($0.frame) })
    #expect(FloatingMap.image(map, compact: false, previousWidth: 48).tiffRepresentation != nil)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func animatedViewportMatchesRestingButton() async throws {
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    button.wantsLayer = true
    button.imagePosition = .imageTrailing
    button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    var strip = Strip()
    strip.update(windows: [1, 2, 3], focused: 2)
    let screen = CGRect(x: 0, y: 0, width: 1600, height: 900)
    let frames: [UInt32: CGRect] = [
        1: CGRect(x: -800, y: 0, width: 800, height: 900),
        2: CGRect(x: 0, y: 0, width: 800, height: 900),
        3: CGRect(x: 800, y: 0, width: 800, height: 900)
    ]
    let diagram = strip.diagram(frames: frames, viewport: screen)
    let icon = try #require(MenuGlyph(diagram: diagram, focus: 2, trusted: true, available: true).image())
    let animator = MenuAnimator()
    animator.motion = MenuMotion(diagramMS: 350, unified: false)
    var previous: SpaceInfo?
    func show(_ n: Int) {
        let space = SpaceInfo(id: UInt64(n), key: "test", number: n, current: true)
        animator.update(button, image: icon, title: MenuGlyph.spaceTitle(n), previous: previous, current: space,
                        layoutChanged: false, style: .native, speed: 1, reduceMotion: false, floating: false)
        previous = space
    }
    func resting() throws -> NSBitmapImageRep {
        let rep = try #require(button.bitmapImageRepForCachingDisplay(in: button.bounds))
        button.cacheDisplay(in: button.bounds, to: rep)
        return rep
    }
    // Compare the visible silhouette, excluding the status item's horizontal padding.
    func silhouette(_ rep: NSBitmapImageRep) -> [[Int]] {
        let rows = (0..<rep.pixelsHigh).map { y in
            (0..<rep.pixelsWide).filter { x in (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.25 }
        }
        let left = rows.compactMap(\.first).min() ?? 0
        return rows.map { row in row.map { $0 - left } }
    }
    show(4)
    try await Task.sleep(for: .milliseconds(500))
    let start = try resting()
    show(10)
    let tracks = try #require(button.layer?.sublayers?.last?.sublayers)
    let layers = try #require(tracks.first?.sublayers)
    let labels = try #require(tracks.last?.sublayers)
    try #require(labels.count == 2)
    try #require(layers.count == 2)
    for (graphic, label) in zip(layers, labels) {
        let rep = NSBitmapImageRep(cgImage: graphic.contents as! CGImage)
        let cut = Int((CGFloat(rep.pixelsWide) * label.contentsRect.maxX).rounded())
        let scale = CGFloat(rep.pixelsWide) / (graphic.bounds.width + label.bounds.width)
        // Check the actual rendered gap on both sides of the split.
        for x in (cut - 1)...cut {
            let clear = (0..<rep.pixelsHigh).allSatisfy { y in
                (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) < 0.01
            }
            #expect(clear)
        }
        let inset = Int((label.bounds.height - tracks[1].bounds.height) * scale / 2)
        for y in 0..<rep.pixelsHigh where y < inset || y >= rep.pixelsHigh - inset {
            let clear = (0..<cut).allSatisfy { x in
                (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) < 0.01
            }
            #expect(clear)
        }
        #expect(graphic.contentsRect.minX == label.contentsRect.maxX)
        #expect(graphic.bounds.width >= icon.size.width)
        #expect(label.contentsRect.minX == 0)
    }
    let outgoing = NSBitmapImageRep(cgImage: layers[0].contents as! CGImage)
    let incoming = NSBitmapImageRep(cgImage: layers[1].contents as! CGImage)
    try await Task.sleep(for: .milliseconds(500))
    let finish = try resting()
    #expect(silhouette(start) == silhouette(outgoing))
    #expect(silhouette(finish) == silhouette(incoming))
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func labSlidesOnlyOriginAndDestinationAsWholeButtons() async throws {
    try await checkWholeButtonSlide(width: NSStatusItem.variableLength)
    try await checkWholeButtonSlide(width: 78)
}

@MainActor private func checkWholeButtonSlide(width: CGFloat) async throws {
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: width)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    button.wantsLayer = true
    button.imagePosition = .imageTrailing
    button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    let animator = MenuAnimator()
    animator.motion = MenuMotion(diagramMS: 300, landingOnly: false)
    var previous: SpaceInfo?
    func show(_ n: Int) {
        let space = SpaceInfo(id: UInt64(n), key: "test", number: n, current: true)
        animator.update(button, image: FloatingMap.image(nil, compact: false, previousWidth: n == 1 ? 32 : 56),
                        title: MenuGlyph.spaceTitle(n), previous: previous, current: space, layoutChanged: false,
                        style: .native, speed: 1, reduceMotion: false, floating: false)
        previous = space
    }
    show(1)
    try await Task.sleep(for: .milliseconds(400))
    show(4)
    let tracks = try #require(button.layer?.sublayers?.last?.sublayers)
    let strip = try #require(tracks.first)
    #expect(tracks.last?.sublayers?.isEmpty != false)
    let cards = try #require(strip.sublayers)
    try #require(cards.count == 2)
    for card in cards {
        #expect(card.contentsRect == CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(card.animationKeys() == ["position.x"])
        #expect(card.opacity == 1 && card.transform.m11 == 1)
    }
    let push = try #require(cards[1].animation(forKey: "position.x") as? CABasicAnimation)
    #expect(push.duration == 0.30)
    #expect(try #require(push.fromValue as? Double) > strip.bounds.midX)
    let glide = try #require(push.timingFunction)
    var entry: [Float] = [0, 0]
    glide.getControlPoint(at: 1, values: &entry)
    #expect(entry[1] >= 0.8 * entry[0])
    try await Task.sleep(for: .milliseconds(135))
    let visible = try #require(cards[0].presentation()).position.x
    show(1)
    let reverse = try #require(cards[0].animation(forKey: "position.x") as? CABasicAnimation)
    let start = try #require(reverse.fromValue as? Double)
    #expect(abs(start - visible) < 6)
    #expect(start < strip.bounds.midX)
    try await Task.sleep(for: .milliseconds(500))
    show(10)
    let confirmed = try #require(strip.sublayers?.last?.animation(forKey: "position.x"))
    #expect(confirmed.fillMode != .backwards)
    #expect(strip.sublayers?.count == 2)
    #expect(strip.sublayers?.last?.animation(forKey: "position.x")?.duration == push.duration)
    let moving = try #require(strip.sublayers?.last)
    let initialBounds = moving.bounds
    let latest = FloatingMap.image(nil, compact: true, previousWidth: 22)
    animator.update(button, image: latest, title: MenuGlyph.spaceTitle(10), previous: previous, current: previous,
                    layoutChanged: true, style: .native, speed: 1, reduceMotion: false, floating: false)
    #expect(moving.bounds == initialBounds)
    #expect(strip.sublayers?.last === moving)
    #expect(button.title.isEmpty)
    try await Task.sleep(for: .milliseconds(500))
    #expect(button.image?.size == latest.size)
    #expect(button.title == MenuGlyph.spaceTitle(10))
    show(1)
    let back = try #require(strip.sublayers?.last?.animation(forKey: "position.x") as? CABasicAnimation)
    #expect(try #require(back.fromValue as? Double) < strip.bounds.midX)
    show(1)
    #expect(strip.sublayers?.count == 2)
    animator.update(button, image: animator.image, title: MenuGlyph.spaceTitle(1), previous: previous, current: previous,
                    layoutChanged: false, style: .native, speed: 1, reduceMotion: true, floating: false)
    #expect(button.title == MenuGlyph.spaceTitle(1))
    #expect(strip.superlayer?.superlayer == nil)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func landingKeepsDestinationVisibleAndWithinSlot() async throws {
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: 78)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    button.wantsLayer = true
    button.imagePosition = .imageTrailing
    button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    let layer = try #require(button.layer)
    let animator = MenuAnimator()
    var previous: SpaceInfo?
    func show(_ n: Int, reduce: Bool = false, arrival: CFTimeInterval? = nil) {
        let space = SpaceInfo(id: UInt64(n), key: "test", number: n, current: true)
        animator.update(button, image: FloatingMap.image(nil, compact: false, previousWidth: Diagram.maxBarWidth),
                        title: MenuGlyph.spaceTitle(n), previous: previous, current: space, layoutChanged: true,
                        style: .native, speed: 1, reduceMotion: reduce, floating: false, arrival: arrival)
        previous = space
    }
    show(9)
    for n in [10, 4] {
        let arrival = n == 10 ? CACurrentMediaTime() + 0.02 : nil
        show(n, arrival: arrival)
        let strip = try #require(layer.sublayers?.last?.sublayers?.first)
        #expect(strip.sublayers?.count == 1)
        let card = try #require(strip.sublayers?.first)
        if arrival != nil {
            animator.confirmLanding(on: 99)
            #expect(card.animationKeys() == nil)
            animator.confirmLanding(on: UInt64(n))
        }
        let lane = try #require(card.sublayers?.first)
        #expect(lane.masksToBounds)
        #expect(lane.sublayers?.count == 2)
        let outgoing = try #require(lane.sublayers?.first)
        let incoming = try #require(lane.sublayers?.last)
        #expect(!lane.bounds.intersects(incoming.frame))
        #expect(lane.bounds.contains(outgoing.frame), "\(lane.bounds) vs \(outgoing.frame)")
        try await waitForMenuSlide(incoming)
        let slide = try #require(incoming.animation(forKey: "position.x") as? CABasicAnimation)
        let exit = try #require(outgoing.animation(forKey: "position.x") as? CABasicAnimation)
        let origin = try #require(slide.fromValue as? Double)
        let end = try #require(slide.toValue as? Double)
        let offset = origin - end
        #expect(n == 10 ? offset > 0 : offset < 0)
        #expect(abs(offset) >= Double(lane.bounds.width))
        #expect(abs(end - incoming.bounds.midX) < 0.001)
        #expect(exit.beginTime == slide.beginTime)
        #expect(exit.duration == slide.duration)
        #expect(abs(slide.duration - 0.38) < 0.001)
        let curve = try #require(slide.timingFunction)
        var entry: [Float] = [0, 0]
        curve.getControlPoint(at: 1, values: &entry)
        #expect(entry[1] > entry[0])
        if let arrival {
            #expect(slide.beginTime >= arrival + 0.139)
        }
        let clip = try #require(card.sublayers?.last)
        #expect(clip.masksToBounds)
        #expect(clip.frame.maxX == card.sublayers?.first?.frame.minX)
        let digits = try #require(clip.sublayers)
        #expect(digits.count == 2)
        for digit in digits {
            let roll = try #require(digit.animation(forKey: "position.y") as? CABasicAnimation)
            let start = try #require(roll.fromValue as? Double)
            let finish = try #require(roll.toValue as? Double)
            #expect(finish - start == (n == 10 ? -16.0 : 16.0))
            #expect(abs(roll.beginTime - slide.beginTime - 0.09) < 0.002)
            #expect(roll.duration == 0.22)
        }
        #expect(button.title.isEmpty)
        try await Task.sleep(for: .milliseconds(750))
        #expect(button.title == MenuGlyph.spaceTitle(n))
        #expect(strip.superlayer?.superlayer == nil)
    }
    show(1, reduce: true)
    #expect(button.title == MenuGlyph.spaceTitle(1))
}

@Test func predictsOnlyUniqueNumberedSystemShortcuts() {
    var keys = NativeKeys()
    let chord = KeyChord(symbolic: ["enabled": true, "value": ["parameters": [0, 18, 1 << 18]]])
    keys.spaces[.one] = chord
    #expect(keys.menuDestination(code: 18, flags: .maskControl) == nil)
    keys.verified = true
    #expect(keys.menuDestination(code: 18, flags: .maskControl) == 1)
    #expect(keys.menuDestination(code: 18, flags: [.maskControl, .maskShift]) == nil)
    keys.spaces[.previous] = chord
    #expect(keys.menuDestination(code: 18, flags: .maskControl) == nil)
    keys.spaces[.one] = nil
    #expect(keys.menuDestination(code: 18, flags: .maskControl) == nil)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func rapidLandingsIgnoreOldConfirmationAndUseLiveTiming() async throws {
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: 78)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    button.wantsLayer = true
    button.imagePosition = .imageTrailing
    button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    let animator = MenuAnimator()
    let timing = MenuTiming(delayMS: 110, slideMS: 240, rollDelayMS: 50, rollMS: 170, braking: 0.46)
    animator.motion = MenuMotion(timing: timing, diagramMS: Double(timing.slideMS), landingBraking: timing.braking)
    var previous: SpaceInfo?
    let arrival = CACurrentMediaTime() + 0.04
    for n in [4, 1, 10, 4] {
        let target = SpaceInfo(id: UInt64(n), key: "test", number: n, current: true)
        animator.update(button, image: FloatingMap.image(nil, compact: false, previousWidth: Diagram.maxBarWidth),
                        title: MenuGlyph.spaceTitle(n), previous: previous, current: target, layoutChanged: true,
                        style: .native, speed: 1, reduceMotion: false, floating: false, arrival: arrival)
        previous = target
    }
    let card = try #require(button.layer?.sublayers?.last?.sublayers?.first?.sublayers?.first)
    let column = try #require(card.sublayers?.first?.sublayers?.last)
    let digit = try #require(card.sublayers?.last?.sublayers?.last)
    animator.confirmLanding(on: 10)
    animator.confirmLanding(on: 1)
    #expect(column.animationKeys() == nil)
    animator.confirmLanding(on: 4)
    #expect(column.animationKeys() == nil)
    // Simulate Mission Control holding the main thread beyond the deadline.
    usleep(210_000)
    let resumed = CACurrentMediaTime()
    try await waitForMenuSlide(column)
    let slide = try #require(column.animation(forKey: "position.x"))
    let roll = try #require(digit.animation(forKey: "position.y"))
    #expect(slide.beginTime >= resumed)
    #expect(abs(slide.duration - 0.24) < 0.002)
    #expect(abs(roll.beginTime - slide.beginTime - 0.05) < 0.002)
    #expect(roll.duration == 0.17)
    try await Task.sleep(for: .milliseconds(550))
    #expect(button.title == MenuGlyph.spaceTitle(4))
    #expect(card.superlayer == nil)
}

@MainActor @Test func scratchpadMarkerKeepsMenuWidthAndSpaceNumber() throws {
    _ = NSApplication.shared
    for width: CGFloat in [38, 78] {
        let item = NSStatusBar.system.statusItem(withLength: width)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button)
        button.wantsLayer = true
        button.title = width == 38 ? "" : "4"
        button.window?.contentView?.layoutSubtreeIfNeeded()
        let parent = try #require(button.layer)
        let animator = MenuAnimator()
        let original = parent.sublayers ?? []
        animator.setScratchpadVisibility(0.5, on: button)
        let marker = try #require(parent.sublayers?.first { !original.contains($0) })
        #expect(marker.opacity == 0.5)
        let outline = try #require(button.image)
        let initialWidth = marker.bounds.width
        animator.setScratchpadVisibility(1, on: button, empty: false)
        #expect(button.image != nil && button.image !== outline)
        #expect(marker.bounds.width > initialWidth)
        #expect(marker.frame.midX == parent.bounds.midX)
        #expect(parent.bounds.contains(marker.frame))
        #expect(item.length == width)
        #expect(button.title == (width == 38 ? "" : "4"))
        animator.setScratchpadVisibility(0, on: button)
        #expect(marker.superlayer == nil)
        #expect(button.image == nil)
    }
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func leadingSpaceNumberFitsBothMenuSizes() throws {
    _ = NSApplication.shared
    for compact in [false, true] {
        let width = MenuGlyph.itemWidth(compact: compact, numbered: true)
        #expect(width == (compact ? 54 : 78))
        let item = NSStatusBar.system.statusItem(withLength: width)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button)
        button.imagePosition = .imageTrailing
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        button.image = FloatingMap.image(nil, compact: compact, previousWidth: Diagram.maxBarWidth)
        let cell = try #require(button.cell)
        for n in [9, 10] {
            button.title = MenuGlyph.spaceTitle(n)
            button.window?.contentView?.layoutSubtreeIfNeeded()
            let text = cell.titleRect(forBounds: button.bounds)
            let icon = cell.imageRect(forBounds: button.bounds)
            #expect(text.minX >= 0 && text.maxX < icon.minX)
            #expect(icon.maxX <= width)
            #expect(button.intrinsicContentSize.width <= width)
            #expect(item.length == width)
        }
    }
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func observedSpaceSwitchesAnimateWithoutPrediction() async throws {
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: MenuGlyph.itemWidth(compact: false, numbered: true))
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    button.wantsLayer = true
    button.imagePosition = .imageTrailing
    button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    let animator = MenuAnimator()
    var previous: SpaceInfo?
    var priorGlyph: MenuGlyph?
    for n in [1, 4, 1, 4, 1] {
        let target = SpaceInfo(id: UInt64(n), key: "test", number: n, current: true)
        var strip = Strip()
        strip.update(windows: n == 1 ? [1, 2] : [1, 2, 3, 4], focused: 1)
        let glyph = MenuGlyph(diagram: strip.diagram(), focus: 1, trusted: true, available: true)
        animator.update(button, image: glyph.image(), title: MenuGlyph.spaceTitle(n),
                        previous: previous, current: target, layoutChanged: true,
                        style: glyph.canAnimate(from: priorGlyph) ? .native : .instant,
                        speed: 1, reduceMotion: false, floating: false, arrival: nil)
        if previous != nil {
            let card = try #require(button.layer?.sublayers?.last?.sublayers?.first?.sublayers?.first)
            let icon = try #require(card.sublayers?.first?.sublayers?.last)
            let digit = try #require(card.sublayers?.last?.sublayers?.last)
            // A Space notification alone cannot start the clocks until
            // the status window has had a chance to report occlusion.
            #expect(icon.animation(forKey: "position.x") == nil)
            #expect(digit.animation(forKey: "position.y") == nil)
            try await waitForMenuSlide(icon)
            let glide = try #require(icon.animation(forKey: "position.x") as? CABasicAnimation)
            let start = try #require(glide.fromValue as? Double)
            let end = try #require(glide.toValue as? Double)
            #expect(n == 4 ? start > end : start < end)
            #expect(digit.animation(forKey: "position.y") != nil)
        }
        priorGlyph = glyph
        previous = target
    }
}

// A newly created status item can initially be occluded.
@MainActor func waitForMenuSlide(_ layer: CALayer) async throws {
    for _ in 0..<80 {
        if layer.animation(forKey: "position.x") != nil { return }
        try await Task.sleep(for: .milliseconds(10))
    }
}

@Test func rapidSpaceShortcutsDropPredictionsUntilNavigationSettles() {
    var cadence = MenuShortcutCadence()
    #expect(cadence.prediction(pressed: 1, now: 1.04) == 1.25)
    #expect(!cadence.followsCurrentSpace(at: 1.1))
    #expect(cadence.prediction(pressed: 1.4, now: 1.42) == nil)
    #expect(cadence.prediction(pressed: 1.95, now: 1.99) == nil)
    #expect(cadence.followsCurrentSpace(at: 2.45))
    #expect(!cadence.followsCurrentSpace(at: 2.8))
    #expect(cadence.prediction(pressed: 3, now: 3.02) == 3.25)
    #expect(!cadence.followsCurrentSpace(at: 3.1))
}

@Test func delayedSpaceShortcutCannotRestartAnOldTransition() {
    var cadence = MenuShortcutCadence()
    #expect(cadence.prediction(pressed: 10, now: 10.6) == nil)
    #expect(cadence.followsCurrentSpace(at: 10.61))
    #expect(cadence.prediction(pressed: 10.35, now: 10.61) == nil)
    #expect(cadence.prediction(pressed: 12, now: 12.08) == 12.25)
}

@MainActor @Test func rapidSpaceMotionReplacesThePreviousDirection() throws {
    let layer = CALayer()
    for direction in [MenuSlide.fromRight, .fromLeft, .fromRight] {
        layer.add(direction.rapidAnimation(), forKey: MenuSlide.rapidKey)
        #expect(layer.animationKeys() == [MenuSlide.rapidKey])
        let group = try #require(layer.animation(forKey: MenuSlide.rapidKey) as? CAAnimationGroup)
        #expect(group.duration == 0.14)
        let parts = try #require(group.animations as? [CABasicAnimation])
        #expect(parts.count == 2)
        for part in parts {
            #expect(part.isAdditive)
            #expect(part.duration == group.duration)
            #expect(part.toValue as? Double == 0)
        }
        let shift = try #require(parts.first { $0.keyPath == "transform.translation.x" })
        #expect(shift.fromValue as? Double == (direction == .fromRight ? 4 : -4))
    }
    #expect(layer.opacity == 1)
    #expect(CATransform3DIsIdentity(layer.transform))
}

@Test func menuPaceReachesFullMotionAtOneSecondWithoutALastStep() {
    func ms(_ interval: Double) -> Double {
        MenuPace(interval: interval).duration(full: 0.38) * 1000
    }
    #expect(ms(0.1) == 140)
    #expect(ms(0.30) == 140)
    #expect(ms(0.45).rounded() == 176)
    #expect(ms(0.60).rounded() == 243)
    #expect(ms(0.80).rounded() == 336)
    #expect(ms(0.90).rounded() == 368)
    #expect(ms(0.95).rounded() == 377)
    #expect(ms(1) == 380)
    #expect(ms(2) == 380)
    let samples = (0...1100).map { ms(Double($0) / 1000) }
    #expect(zip(samples, samples.dropFirst()).allSatisfy { $1 >= $0 && $1 - $0 < 0.51 })
    #expect(MenuPace(interval: 0.45).duration(full: 0.1) == 0.1)
}

@Test func menuPaceUsesShortcutTimeAndPredictsOnlyAfterAPause() {
    var cadence = MenuShortcutCadence()
    _ = cadence.prediction(pressed: 2, now: 2.08)
    #expect(cadence.motion(at: 2.09) == .full)
    _ = cadence.prediction(pressed: 2.64, now: 2.70)
    let a = cadence.motion(at: 2.95)
    #expect(cadence.prediction(pressed: 3.30, now: 3.31) == nil)
    let b = cadence.motion(at: 3.32)
    #expect(b.weight > a.weight && b.weight - a.weight < 0.05)
    _ = cadence.prediction(pressed: 3.5, now: 3.51)
    #expect(cadence.motion(at: 3.52) == .short)
    #expect(cadence.prediction(pressed: 4.5, now: 4.51) == 4.75)
    #expect(cadence.motion(at: 4.52) == .full)
}
