import AppKit
import Columns

// Most windows need one layer. For asymmetric corners, clip four complete
// outlines to disjoint, pixel-aligned quadrants of the same rectangle.
final class OutlineView: NSView {
    private let root = CALayer()
    private let clips = (0..<4).map { _ in CALayer() }
    private let rings = (0..<4).map { _ in CALayer() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer = root
        wantsLayer = true
        for i in clips.indices {
            clips[i].masksToBounds = true
            clips[i].addSublayer(rings[i])
            root.addSublayer(clips[i])
        }
    }

    required init?(coder: NSCoder) { nil }

    func render(size: CGSize, scale: CGFloat, radii: [CGFloat], thickness: CGFloat,
                continuous: Bool, color: CGColor) {
        let uniform = radii.allSatisfy { $0 == radii[0] }
        let x = (size.width * scale / 2).rounded() / scale
        let y = (size.height * scale / 2).rounded() / scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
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

final class OutlinePanel: NSPanel {
    private let outline = OutlineView(frame: .zero)
    private var cache = CornerCache()
    private struct Style: Equatable {
        let size: CGSize
        let scale: CGFloat
        let radii: [CGFloat]
        let width: CGFloat
        let continuous: Bool
        let color: CGColor
    }
    private var applied: Style?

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
        level = .floating
        contentView = outline
    }

    func draw(_ rect: CGRect, id: UInt32, owner: pid_t, preferences: Preferences) {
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
        if frame != bounds { setFrame(bounds, display: false) }
        if applied != style {
            outline.render(size: style.size, scale: style.scale, radii: style.radii,
                           thickness: width, continuous: style.continuous, color: style.color)
            applied = style
        }
        if !isVisible {
            let fade = preferences.motionStyle != .instant && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            alphaValue = fade ? 0 : 1
            orderFrontRegardless()
            if fade {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.09
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    animator().alphaValue = 1
                }
            }
        }
    }
}
