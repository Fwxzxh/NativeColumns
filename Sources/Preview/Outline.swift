import AppKit
import Columns

// Most windows need one layer. For asymmetric corners, clip four complete
// outlines to disjoint, pixel-aligned quadrants of the same rectangle.
final class OutlineView: NSView {
    private let root = CALayer()
    private let artwork = CALayer()
    private let clips = (0..<4).map { _ in CALayer() }
    private let rings = (0..<4).map { _ in CALayer() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer = root
        wantsLayer = true
        artwork.anchorPoint = .zero
        root.addSublayer(artwork)
        for i in clips.indices {
            clips[i].masksToBounds = true
            clips[i].addSublayer(rings[i])
            artwork.addSublayer(clips[i])
        }
    }

    required init?(coder: NSCoder) { nil }

    // Position and opacity share one commit. Only opacity is interpolated:
    // geometry must stay locked to the current WindowServer sample.
    func present(_ rect: CGRect, opacity: Float, first: Bool, entering: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let y = root.isGeometryFlipped ? bounds.height - rect.maxY : rect.minY
        artwork.position = CGPoint(x: rect.minX, y: y)
        artwork.setAffineTransform(CGAffineTransform(scaleX: rect.width / artwork.bounds.width,
                                                   y: rect.height / artwork.bounds.height))
        if first { artwork.removeAnimation(forKey: "landing") }
        guard first || artwork.opacity != opacity else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = first ? (entering ? opacity : 0) : (artwork.presentation()?.opacity ?? artwork.opacity)
        fade.toValue = opacity
        fade.duration = 0.045
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        artwork.opacity = opacity
        artwork.add(fade, forKey: "landing")
    }

    // A Space change moves the window itself. Keep its stroke geometry and
    // color fixed, and fade the entire outline as one surface.
    func fade(leaving: Bool, speed: Double, sliding: Bool = false) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = leaving ? (artwork.presentation()?.opacity ?? artwork.opacity) : 0
        fade.toValue = leaving ? 0 : 1
        fade.duration = (sliding ? 0.075 : leaving ? 0.09 : 0.16) / min(1.5, max(0.5, speed))
        fade.timingFunction = CAMediaTimingFunction(name: sliding ? .easeOut : .easeInEaseOut)
        fade.isRemovedOnCompletion = !leaving
        fade.fillMode = .forwards
        artwork.add(fade, forKey: "spaceFade")
    }

    var slideVisible: Bool { (artwork.presentation()?.opacity ?? artwork.opacity) > 0.02 }

    func cancelSpaceFade() { artwork.removeAnimation(forKey: "spaceFade") }

    func cancelEntrance() {
        for ring in rings { ring.removeAnimation(forKey: "focusEntrance") }
    }

    func animate(_ effect: FocusEntrance.Effect, style: MotionStyle, accent: NSColor) {
        cancelEntrance()
        guard let curve = style.layerCurve else { return }

        for i in rings.indices where !clips[i].isHidden {
            let ring = rings[i]
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = effect.rapid ? 0.90 : 0.66
            fade.toValue = 1
            fade.duration = effect.duration * 0.52
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            var components: [CAAnimation] = [fade]
            if !effect.rapid {
                // A CALayer border grows inward from its outer rim. The model
                // always holds the final width, so the stroke stays outside the app.
                let weight = CABasicAnimation(keyPath: "borderWidth")
                weight.fromValue = max(1 / ring.contentsScale, ring.borderWidth * 0.76)
                weight.toValue = ring.borderWidth
                weight.duration = effect.duration
                weight.timingFunction = curve
                components.append(weight)
                if let light = accent.usingColorSpace(.sRGB)?.blended(withFraction: 0.14, of: .white) {
                    let tint = CABasicAnimation(keyPath: "borderColor")
                    tint.fromValue = light.cgColor
                    tint.toValue = ring.borderColor
                    tint.duration = effect.duration
                    tint.timingFunction = curve
                    components.append(tint)
                }
            }
            let group = CAAnimationGroup()
            group.animations = components
            group.duration = effect.duration
            ring.add(group, forKey: "focusEntrance")
        }
    }

    func render(size: CGSize, scale: CGFloat, radii: [CGFloat], thickness: CGFloat,
                continuous: Bool, color: CGColor, origin: CGPoint = .zero, canvasHeight: CGFloat? = nil) {
        let uniform = radii.allSatisfy { $0 == radii[0] }
        let x = (size.width * scale / 2).rounded() / scale
        let y = (size.height * scale / 2).rounded() / scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let originY = root.isGeometryFlipped ? (canvasHeight ?? size.height) - origin.y - size.height : origin.y
        artwork.position = CGPoint(x: origin.x, y: originY)
        artwork.bounds = CGRect(origin: .zero, size: size)
        for i in clips.indices {
            let clip = clips[i]
            clip.isHidden = uniform && i != 0
            if clip.isHidden { continue }
            let right = i == 1 || i == 2
            let high = (i < 2) != root.isGeometryFlipped
            let region = uniform ? CGRect(origin: .zero, size: size) :
                CGRect(x: right ? x : 0, y: high ? y : 0,
                       width: right ? size.width - x : x, height: high ? size.height - y : y)
            clip.frame = region
            let ring = rings[i]
            ring.frame = CGRect(x: -region.minX, y: -region.minY, width: size.width, height: size.height)
            ring.contentsScale = scale
            ring.cornerCurve = continuous ? .continuous : .circular
            ring.cornerRadius = radii[i]
            ring.borderWidth = thickness
            ring.borderColor = color
        }
    }
}

struct DividerCanvas {
    let maximum: CGRect
    let bounds: CGRect
    private(set) var latest: CGRect?

    mutating func sample(_ observed: CGRect) -> CGRect? {
        guard !observed.isEmpty else { return nil }
        let local = MissionPath.localBounds(frame: observed, destination: maximum,
                                            base: CGRect(origin: .zero, size: bounds.size))
        let next = local.offsetBy(dx: bounds.minX, dy: bounds.minY)
        guard next != latest else { return nil }
        latest = next
        return local
    }
}

final class OutlinePanel: NSPanel {
    private let outline = OutlineView(frame: .zero)
    private var cache = CornerCache()
    private var entrance = FocusEntrance()
    private struct Style: Equatable {
        var size: CGSize
        let scale: CGFloat
        let radii: [CGFloat]
        let width: CGFloat
        let continuous: Bool
        let color: CGColor
    }
    private var applied: Style?

    // Keep a single transparent panel for the full travel of the edge. Only
    // layer geometry changes per sample, without resizing an NSWindow, querying
    // window corners, changing stacking order or restarting focus animations.
    private var dividerCanvas: DividerCanvas?
    var trackingDivider: Bool { dividerCanvas != nil }

    func beginDivider(_ divider: TileDivider, id: UInt32, gap: CGFloat) {
        guard let style = applied, let screen = NSScreen.screens.first,
              let maximum = divider.maximumFrame(for: id),
              let bounds = OutlineGeometry.bounds(maximum, screen: screen.frame, width: style.width, gap: gap)
        else { return }
        outline.cancelEntrance()
        dividerCanvas = DividerCanvas(maximum: maximum, bounds: bounds)
        setFrame(bounds, display: false)
    }

    // Keep the existing ring and stacking order during a free window drag.
    // A translation needs no new artwork or corner lookup.
    func followDrag(_ observed: CGRect, gap: CGFloat) {
        guard let style = applied, let screen = screen,
              let bounds = OutlineGeometry.bounds(observed, screen: screen.frame, width: style.width, gap: gap),
              bounds != frame else { return }
        if bounds.size == frame.size {
            setFrameOrigin(bounds.origin)
            // AppKit updates frame immediately but normally batches the actual
            // WindowServer move until the next commit. Submit translations now.
            CATransaction.flush()
        } else {
            setFrame(bounds, display: false)
            // draw() compares against the last rendered size, including transient
            // resizes during a slide. A translation alone never changes it.
            applied?.size = bounds.size
            outline.render(size: bounds.size, scale: style.scale, radii: style.radii,
                           thickness: style.width, continuous: style.continuous, color: style.color)
        }
    }

    func followDivider(_ observed: CGRect) {
        guard let style = applied, let local = dividerCanvas?.sample(observed),
              let canvas = dividerCanvas else { return }
        outline.render(size: local.size, scale: style.scale, radii: style.radii, thickness: style.width,
                       continuous: style.continuous, color: style.color, origin: local.origin,
                       canvasHeight: canvas.bounds.height)
    }

    func finishDivider() {
        guard let canvas = dividerCanvas, let style = applied else { return }
        dividerCanvas = nil
        guard let latest = canvas.latest else { return }
        setFrame(latest, display: false)
        outline.render(size: latest.size, scale: style.scale, radii: style.radii,
                       thickness: style.width, continuous: style.continuous, color: style.color)
        applied = nil
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = "NativeColumns Focus"
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        hasShadow = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
        level = .normal
        contentView = outline
    }

    private(set) var outlinedID: UInt32?
    private var trackingBounds: CGRect?
    private var departing = false

    var slideVisible: Bool { outline.slideVisible }

    func beginSlide(preferences: Preferences) -> Bool {
        guard isVisible, !departing, !trackingDivider, preferences.animateOutline,
              preferences.motionStyle != .instant,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        departing = true
        outline.fade(leaving: true, speed: preferences.motionSpeed, sliding: true)
        return true
    }

    func fadeOutForSpaceChange(speed: Double) {
        guard isVisible, !departing else { return }
        departing = true
        outline.fade(leaving: true, speed: speed)
    }

    func track(_ rect: CGRect, destination: CGRect, opacity: CGFloat, id: UInt32,
               owner: pid_t, preferences: Preferences, entering: Bool) {
        let first = !isVisible
        if first {
            trackingBounds = nil
            draw(destination, id: id, owner: owner, windowAbove: nil, preferences: preferences,
                 restoring: true, tracking: true)
        }
        guard let base = trackingBounds else { return }
        let local = MissionPath.localBounds(frame: rect, destination: destination, base: base)
        outline.present(local, opacity: Float(opacity), first: first, entering: entering)
        if first { orderFrontRegardless() }
    }

    func draw(_ rect: CGRect, id: UInt32, owner: pid_t, windowAbove: UInt32?, preferences: Preferences,
              restoring: Bool = false, tracking: Bool = false, spaceArrival: Bool = false) {
        let width = CGFloat(preferences.thickness)
        let gap = CGFloat(preferences.borderGap)
        guard let screen = NSScreen.screens.first, preferences.outline,
              let bounds = OutlineGeometry.bounds(rect, screen: screen.frame, width: width, gap: gap)
        else { orderOut(nil); return }
        let corners: OutlineCorners
        if preferences.automaticRadius {
            let fallback: CGFloat = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 ? 16 : 9
            corners = cache.resolve(id: id, pid: owner, size: rect.size,
                                    now: ProcessInfo.processInfo.systemUptime, fallback: fallback) {
                WindowCorners.read(id)
            }
        } else {
            corners = OutlineCorners(uniform: CGFloat(preferences.manualRadius))
        }
        let style = Style(size: bounds.size, scale: screen.backingScaleFactor,
                          radii: corners.outerRadii(size: rect.size, margin: width + gap),
                          width: width, continuous: preferences.continuousCorners,
                          color: preferences.accent.color.cgColor)
        let padding = tracking ? MissionPath.revealDistance : 0
        let canvas = bounds.insetBy(dx: -padding, dy: -padding)
        if frame != canvas { setFrame(canvas, display: false) }
        let reduced = restoring || !preferences.animateOutline || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let effect = entrance.transition(id: id, owner: owner, visible: isVisible,
                                         time: CACurrentMediaTime(), style: preferences.motionStyle,
                                         speed: preferences.motionSpeed, reduceMotion: reduced)
        if applied != style || reduced || preferences.motionStyle == .instant {
            outline.cancelEntrance()
        }
        if applied != style {
            outline.render(size: style.size, scale: style.scale, radii: style.radii,
                           thickness: width, continuous: style.continuous, color: style.color)
            applied = style
        }
        if departing || effect != nil || reduced || preferences.motionStyle == .instant {
            outline.cancelSpaceFade()
            departing = false
        }
        if let effect {
            if spaceArrival {
                outline.cancelEntrance()
                outline.fade(leaving: false, speed: preferences.motionSpeed)
            } else {
                outline.animate(effect, style: preferences.motionStyle, accent: preferences.accent.color)
            }
        }
        if tracking {
            trackingBounds = CGRect(origin: CGPoint(x: padding, y: padding), size: bounds.size)
            return
        }
        outlinedID = id
        // Keep PiP and dialogs above the ring, including normal-level overlays.
        // Recheck when the app raises its window even if focus hasn't changed.
        if !isVisible || windowAbove != UInt32(exactly: windowNumber) {
            order(.above, relativeTo: Int(id))
        }
    }
}

// Consume an arrival only on a drawable window. An empty or floating Space
// must not change the animation of an unrelated focus event much later.
struct SpaceOutline {
    enum Phase { case waiting, arrival, normal }
    private var waiting = false
    private var deadline: CFTimeInterval?

    mutating func begin() {
        waiting = true
        deadline = nil
    }

    mutating func ready(at time: CFTimeInterval) {
        guard waiting else { return }
        waiting = false
        deadline = time + 0.6
    }

    mutating func draw(at time: CFTimeInterval) -> Phase {
        if waiting { return .waiting }
        guard let deadline else { return .normal }
        self.deadline = nil
        return time <= deadline ? .arrival : .normal
    }
}
