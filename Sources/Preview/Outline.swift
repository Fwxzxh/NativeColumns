import AppKit
import Columns

final class OutlineView: NSView {
    var stroke: NSColor = .systemBlue
    var thickness: CGFloat = 3
    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        let rect = bounds.insetBy(dx: thickness / 2, dy: thickness / 2)
        let radius = 13 + thickness / 2
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        path.lineWidth = thickness
        stroke.setStroke()
        path.stroke()
    }
}

final class OutlinePanel: NSPanel {
    private let outline = OutlineView()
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

    func draw(_ rect: CGRect, preferences: Preferences) {
        let width = CGFloat(preferences.thickness)
        guard let screen = NSScreen.screens.first, preferences.outline,
              let bounds = OutlineGeometry.bounds(rect, screen: screen.frame, width: width)
        else { orderOut(nil); return }
        let color = preferences.accent.color
        if frame != bounds || outline.thickness != width || outline.stroke != color || !isVisible {
            outline.thickness = width
            outline.stroke = color
            outline.needsDisplay = true
            setFrame(bounds, display: true)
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
