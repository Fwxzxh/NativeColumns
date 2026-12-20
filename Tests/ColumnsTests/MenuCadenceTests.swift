import AppKit
import Columns
import Testing
@testable import Preview

// This opt-in benchmark uses a real status item but never registers hotkeys or moves windows.
@MainActor private final class MenuCadenceProbe: NSObject {
    enum Mode: String, CaseIterable { case unchanged, once, imageOnly, animated }
    let visibleStats = MenuProbeStats()
    let unpublishedStats = MenuProbeStats()
    private lazy var visible = MenuFocus(stats: visibleStats)
    private lazy var unpublished = MenuFocus(stats: unpublishedStats) { _, image in withExtendedLifetime(image) {} }
    private var animator: MenuFocus?
    private var start = 0.0
    private var previous: Double?
    private var gaps = [Double]()
    private let timing = Timing(style: .spring, distance: 1276)

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if let previous { gaps.append((now - previous) * 1000) }
        previous = now
        animator?.scrollProgress(timing.sample(at: link.targetTimestamp - start).progress)
    }

    func run(_ mode: Mode, screen: NSScreen, button: NSStatusBarButton,
             from: MenuGlyph, to: MenuGlyph) async throws -> [Double] {
        previous = nil
        gaps.removeAll(keepingCapacity: true)
        button.image = from.image()
        try await Task.sleep(for: .milliseconds(80))
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        defer { link.invalidate(); animator?.cancel(); animator = nil }
        start = CACurrentMediaTime()
        link.add(to: .main, forMode: .common)
        if mode != .unchanged { button.image = to.image() }
        if mode == .animated || mode == .imageOnly {
            let animator = mode == .animated ? visible : unpublished
            self.animator = animator
            animator.move(button, from: from, to: to, timing: MenuTiming(), style: .spring,
                          speed: 1, following: true)
            #expect(animator.shown != nil)
        }
        try await Task.sleep(for: .milliseconds(250))
        return gaps
    }
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_MENU_CADENCE"] == "1"))
func measureMenuCadence() async throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.screens.first)
    try #require(!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    let item = NSStatusBar.system.statusItem(withLength: 106)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    let probe = MenuCadenceProbe()
    let area = CGRect(x: 0, y: 30, width: 2560, height: 1410)
    var strip = Strip()
    strip.update(windows: [1, 2, 3, 4, 5], focused: 2)
    func glyph(_ focus: UInt32) -> MenuGlyph {
        let frames = strip.allFrames(in: area, minimums: [:], focus: focus)
        return MenuGlyph(diagram: strip.diagram(frames: frames, viewport: area),
                         focus: focus, trusted: true, available: true)
    }
    let left = glyph(2), right = glyph(3)
    try #require(left.pose != right.pose)
    var samples: [MenuCadenceProbe.Mode: [Double]] = [:]
    let modes = MenuCadenceProbe.Mode.allCases
    for round in 0..<12 {
        for index in modes.indices {
            let mode = modes[(index + round) % modes.count]
            let reverse = round % 2 == 1
            let gaps = try await probe.run(mode, screen: screen, button: button,
                                           from: reverse ? right : left, to: reverse ? left : right)
            try #require(!gaps.isEmpty)
            samples[mode, default: []] += gaps
        }
    }
    print("MenuCadence maximumHz", screen.maximumFramesPerSecond)
    for mode in modes {
        let gaps = try #require(samples[mode])
        let stats = MotionTelemetry.Distribution(gaps)
        let hz = 1000 * Double(gaps.count) / gaps.reduce(0, +)
        print("MenuCadence", mode.rawValue, "intervals", gaps.count, "Hz", hz,
              "medianMs", stats.median ?? 0, "p95Ms", stats.p95 ?? 0)
    }
    for (name, stats) in [("animated", probe.visibleStats), ("imageOnly", probe.unpublishedStats)] {
        let timings = stats.samples
        for stage in ["menuTick", "menuImage", "menuAssign"] where stage != "menuAssign" || name == "animated" {
            let samples = try #require(timings[stage])
            let row = MotionTelemetry.Distribution(samples)
            #expect(samples.count > 0)
            print("MenuCadence", name, stage, "medianMs", row.median ?? 0, "p95Ms", row.p95 ?? 0)
        }
    }
}

@MainActor final class MenuProbeStats {
    enum Stage: String { case menuTick, menuImage, menuAssign }
    var samples: [String: [Double]] = [:]

    func measure<T>(_ stage: Stage, _ body: () -> T) -> T {
        let start = CACurrentMediaTime()
        let value = body()
        let elapsed = CACurrentMediaTime() - start
        samples[stage.rawValue, default: []].append(elapsed * 1000)
        return value
    }
}

// Reproduce the former per-frame status item updates only in the benchmark target.
extension MenuPose {
    func toward(_ target: Self, focusProgress: CGFloat, viewportProgress: CGFloat) -> Self {
        func mix(_ a: CGRect?, _ b: CGRect?, _ t: CGFloat) -> CGRect? {
            guard let a, let b, t < 1 else { return b }
            if t <= 0 { return a }
            func lerp(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
            let x = lerp(a.minX, b.minX)
            return CGRect(x: x, y: lerp(a.minY, b.minY), width: lerp(a.maxX, b.maxX) - x,
                          height: lerp(a.height, b.height))
        }
        var result = target
        result.focus = mix(focus, target.focus, focusProgress)
        for (id, rect) in target.thumbs { result.thumbs[id] = mix(thumbs[id], rect, focusProgress) }
        result.marker = mix(marker, target.marker, viewportProgress)
        return result
    }
}

extension MenuGlyph {
    var pose: MenuPose? {
        guard trusted, available, let diagram, diagram.count > 0 else { return nil }
        let size = CGSize(width: compact ? 22 : diagram.barWidth, height: 16)
        let cells = diagram.cells(size: size, compact: true, focus: focus)
        return MenuPose(cells: cells, focus: focus, compact: compact,
                        viewport: compact ? nil : diagram.viewport(in: cells))
    }
}

@MainActor final class MenuFocus: NSObject {
    private let stats: MenuProbeStats
    private let publish: (NSStatusBarButton, NSImage?) -> Void
    private var link: CADisplayLink?
    private weak var button: NSStatusBarButton?
    private var target: MenuGlyph?
    private var origin: MenuPose?
    private var destination: MenuPose?
    private(set) var shown: MenuPose?
    private var start = 0.0
    private var scroll: Double?
    private var focusDuration = 0.0
    private var markerDuration = 0.0
    private var curve = Timing(style: .native, distance: 1274)

    init(stats: MenuProbeStats = MenuProbeStats(), publish: @escaping (NSStatusBarButton, NSImage?) -> Void = { $0.image = $1 }) {
        self.stats = stats
        self.publish = publish
        super.init()
    }

    func cancel() {
        link?.invalidate()
        link = nil
        shown = nil
        target = nil
        scroll = nil
    }

    func move(_ button: NSStatusBarButton, from old: MenuGlyph, to next: MenuGlyph,
              timing: MenuTiming, style: MotionStyle, speed: Double, following: Bool) {
        let initial = shown ?? old.pose
        cancel()
        guard let initial, let final = next.pose, initial != final, let screen = NSScreen.screens.first,
              style != .instant, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        self.button = button
        origin = initial
        destination = final
        target = next
        start = CACurrentMediaTime()
        focusDuration = Double(timing.focusMS ?? 180) / 1000 / speed
        let markerMS = timing.viewportMS ?? 0
        markerDuration = markerMS == 0 ? focusDuration : Double(markerMS) / 1000 / speed
        if following && markerMS == 0 { scroll = 0 }
        curve = Timing(style: timing.focusCurve.flatMap { LiveSettings.styles[$0] } ?? style, distance: 1274)
        let display = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link = display
        draw(at: start)
        display.add(to: .main, forMode: .common)
    }

    func scrollProgress(_ value: Double) {
        guard scroll != nil else { return }
        scroll = min(1, max(0, value))
    }

    @objc private func tick(_ display: CADisplayLink) {
        guard link === display else { return }
        stats.measure(.menuTick) { draw(at: display.targetTimestamp) }
    }

    private func draw(at time: Double) {
        guard let button, let target, let origin, let destination else { cancel(); return }
        let elapsed = max(0, time - start)
        func sample(_ duration: Double) -> Double {
            guard duration > 0 else { return 1 }
            return curve.sample(at: elapsed / duration * curve.duration).progress
        }
        let focus = sample(focusDuration)
        let marker = scroll ?? sample(markerDuration)
        if (focus >= 1 && marker >= 1) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            show(target, on: button, pose: nil)
            cancel()
            return
        }
        let pose = origin.toward(destination, focusProgress: focus, viewportProgress: marker)
        if shown != pose {
            shown = pose
            show(target, on: button, pose: pose)
        }
    }

    private func show(_ glyph: MenuGlyph, on button: NSStatusBarButton, pose: MenuPose?) {
        // NSImage can defer drawing. These timings cover only synchronous work.
        let image = stats.measure(.menuImage) { glyph.image(pose: pose) }
        stats.measure(.menuAssign) { publish(button, image) }
    }
}
