import AppKit
import Columns

extension TileDivider {
    // Leave the window edges available to macOS, including beside the handle.
    var handleRect: CGRect {
        let w = min(rect.width, vertical ? 8 : 52)
        let h = min(rect.height, vertical ? 52 : 8)
        return CGRect(x: floor(rect.midX - w / 2), y: floor(rect.midY - h / 2), width: w, height: h)
    }
}

private final class DividerHandle: NSView {
    var vertical = false
    var active = false { didSet { needsDisplay = true } }
    var drag: (() -> Void)?
    var begin: (() -> Void)?
    var leave: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { begin?() }
    override func mouseDragged(with event: NSEvent) { drag?() }
    override func mouseUp(with event: NSEvent) { drag?() }
    override func mouseExited(with event: NSEvent) { leave?() }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: vertical ? .resizeLeftRight : .resizeUpDown)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect, .assumeInside],
                                       owner: self))
    }

    override func draw(_ dirtyRect: NSRect) {
        let length: CGFloat = 36
        let thickness: CGFloat = 4
        let w = min(vertical ? thickness : length, bounds.width)
        let h = min(vertical ? length : thickness, bounds.height)
        let bar = CGRect(x: floor((bounds.width - w)/2), y: floor((bounds.height - h)/2), width: w, height: h)
        let radius = min(w,h)/2
        let path = NSBezierPath(roundedRect: bar, xRadius: radius, yRadius: radius)
        NSColor.black.withAlphaComponent(0.32).setStroke()
        path.lineWidth = 1.5
        path.stroke()
        (active ? NSColor.controlAccentColor : NSColor.white.withAlphaComponent(0.78)).setFill()
        path.fill()
    }
}

@MainActor
final class DividerController: NSObject {
    private let handle = DividerHandle()
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.collectionBehavior = [.transient, .ignoresCycle]
        p.contentView = handle
        handle.begin = { [weak self] in
            guard let self, let hover else { return }
            start(hover, source: nil)
        }
        handle.drag = { [weak self] in
            guard let self, divider != nil, source == nil else { return }
            tick()
        }
        handle.leave = { [weak self] in
            guard let self, !dragging else { return }
            hide()
        }
        return p
    }()

    private var desktop: Desktop?
    private var windows: [UInt32: Window] = [:]
    private var frames: [UInt32: CGRect] = [:]
    private var dividers: [TileDivider] = []
    private var hover: TileDivider?
    private var monitor: Any?
    private var link: CADisplayLink?
    private let sampler = DividerSampler()
    private var previousCoalescing: Bool?
    private var screenTop: CGFloat = 0
    private var divider: TileDivider?
    private var source: UInt32?
    private var anchor: CGFloat = 0
    private var last: CGFloat = 0
    private var handleOrigin = CGPoint.zero
    private var writers: [pid_t: DividerWriter<[UInt32: CGRect]>] = [:]
    private var changed = false
    var dragging: Bool { divider != nil }
    var enabled: () -> Bool = { false }
    var updateOutline: ((TileDivider) -> Void)?
    var finishOutline: (() -> Void)?
    var commit: ((Desktop, TileDivider, CGFloat) -> Void)?

    func configure(_ strip: Strip, desktop: Desktop, box: CGRect, windows: [Window], frames: [UInt32: CGRect]) {
        end()
        self.desktop = desktop
        self.windows = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) })
        self.frames = frames
        dividers = strip.dividers(in: box, frames: frames, minimums: self.windows.mapValues(\.minimum))
        guard !dividers.isEmpty else { stop(); return }
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] event in
            guard let self else { return }
            self.pointer(event.cgEvent?.location ?? self.point, down: event.type == .leftMouseDown)
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        end()
        desktop = nil
        windows = [:]
        frames = [:]
        dividers = []
    }

    private func hide() {
        if hover != nil { panel.orderOut(nil) }
        hover = nil
    }

    private func end() {
        sampler.stop()
        if let previousCoalescing {
            NSEvent.isMouseCoalescingEnabled = previousCoalescing
            self.previousCoalescing = nil
        }
        link?.invalidate()
        link = nil
        divider = nil
        hide()
        if handle.active {
            handle.active = false
            panel.level = .normal
        }
        for writer in writers.values { writer.cancel() }
        for writer in writers.values { writer.drain() }
        writers.removeAll()
        if changed {
            finishOutline?()
            EnhancedUI.shared.update()
        }
        changed = false
    }

    private var point: CGPoint {
        let p = NSEvent.mouseLocation
        return CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)
    }

    private func pointer(_ p: CGPoint, down: Bool) {
        guard !dragging else { return }
        guard let hit = dividers.first(where: {
            down ? $0.rect.insetBy(dx: -10, dy: -10).contains(p) : $0.handleRect.contains(p)
        }),
              enabled(), desktop?.isCurrent == true else { hide(); return }
        if down {
            hide()
            // The system may start a native resize just outside the window.
            let first = hit.coordinate(p) < (hit.vertical ? hit.rect.midX : hit.rect.midY)
            let ids = first ? hit.before : hit.after
            let candidates = ids.filter { frames[$0]?.insetBy(dx: -10, dy: -10).contains(p) == true }
            // Stacked tabs share a frame. Only the frontmost one owns the native drag.
            if let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]],
               let id = rows.lazy.compactMap({ $0["kCGWindowNumber"] as? UInt32 }).first(where: candidates.contains) {
                start(hit, source: id)
            }
            return
        }
        guard hover != hit, NSEvent.pressedMouseButtons == 0 else { return }
        hide()
        // Keep floating windows and dialogs above the gap usable.
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]], !rows.contains(where: { row in
                    guard let layer = row["kCGWindowLayer"] as? Int, layer >= 0,
                          let dict = row["kCGWindowBounds"] as? NSDictionary,
                          let bounds = CGRect(dictionaryRepresentation: dict) else { return false }
                    return bounds.contains(p)
                }) else { return }
        hover = hit
        handle.vertical = hit.vertical
        let rect = hit.handleRect
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        panel.setFrame(CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height), display: true)
        panel.invalidateCursorRects(for: handle)
        handle.needsDisplay = true
        panel.orderFrontRegardless()
    }

    private func start(_ hit: TileDivider, source: UInt32?) {
        guard !dragging, enabled(), desktop?.isCurrent == true, let screen = NSScreen.screens.first else { return }
        divider = hit
        self.source = source
        screenTop = screen.frame.maxY
        anchor = hit.coordinate(point)
        last = 0
        if source == nil {
            handleOrigin = panel.frame.origin
            handle.active = true
            panel.level = .floating
            previousCoalescing = NSEvent.isMouseCoalescingEnabled
            NSEvent.isMouseCoalescingEnabled = false
            sampler.start(refreshRate: screen.maximumFramesPerSecond) { [weak self] in self?.tick() }
            return
        }
        let display = screen.displayLink(target: self, selector: #selector(tick))
        let fps = Float(screen.maximumFramesPerSecond)
        if fps > 60 {
            display.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: fps, preferred: fps)
        }
        link = display
        display.add(to: .main, forMode: .common)
    }

    private func sample(_ hit: TileDivider) -> CGFloat? {
        guard let source else {
            let cursor = NSEvent.mouseLocation
            return (hit.vertical ? cursor.x : screenTop - cursor.y) - anchor
        }
        guard let frame = Window.serverBounds(source) else { return nil }
        return hit.displacement(of: source, to: frame)
    }

    @objc private func tick() {
        guard let desktop, let hit = divider else { return }
        let released = NSEvent.pressedMouseButtons & 1 == 0
        let previous = last
        if let raw = sample(hit) {
            // A native edge may move beyond a clamped limit. Reconcile on release
            // even when the divider itself could not move.
            if raw != 0 { changed = true }
            last = hit.delta(raw)
        }
        // The window may still be catching up even if the pointer has stopped.
        // Keep sampling the ring without submitting duplicate AX requests.
        if !released, last == previous {
            if changed { updateOutline?(hit) }
            return
        }
        guard desktop.isCurrent else { end(); return }
        if released {
            let save = changed
            // Drain before Manager rescans actual frames and applies the exact release position.
            end()
            if save { commit?(desktop, hit, last) }
            return
        }
        if source == nil {
            panel.setFrameOrigin(CGPoint(x: handleOrigin.x + (hit.vertical ? last : 0),
                                         y: handleOrigin.y - (hit.vertical ? 0 : last)))
        }

        // macOS owns the native drag source until release.
        let ids = (hit.before + hit.after).filter { $0 != source }
        for id in ids {
            guard let w = windows[id], desktop.contains(id), !w.app.isTerminated else {
                end()
                return
            }
        }
        if writers.isEmpty {
            let participants = ids.compactMap { windows[$0] }
            EnhancedUI.shared.update(Set(participants.map(\.app)))
            let initial = hit.targets(0)
            for (pid, group) in Dictionary(grouping: participants, by: { $0.record.pid }) {
                let handles = group.map { ResizeHandle(id: $0.id, ax: $0.ax) }
                writers[pid] = DividerWriter(initial: initial) { from, to in
                    for handle in handles {
                        guard let start = from[handle.id], let end = to[handle.id],
                              handle.write(from: start, to: end) else { return false }
                    }
                    return true
                }
            }
        }
        let targets = hit.targets(last)
        for writer in writers.values { writer.submit(targets) }
        updateOutline?(hit)
    }
}

// Only the immutable AX reference crosses the actor boundary. Each app has
// one writer, so consecutive frame changes start at its own last applied frame.
private struct ResizeHandle: @unchecked Sendable {
    let id: UInt32
    let ax: AXUIElement

    func write(from: CGRect, to: CGRect) -> Bool {
        for step in FrameChange.steps(from: from, to: to) {
            switch step {
            case .move(var point):
                guard let value = AXValueCreate(.cgPoint, &point),
                      AXUIElementSetAttributeValue(ax, kAXPositionAttribute as CFString, value) == .success
                else { return false }
            case .resize(var size):
                guard let value = AXValueCreate(.cgSize, &size),
                      AXUIElementSetAttributeValue(ax, kAXSizeAttribute as CFString, value) == .success
                else { return false }
            }
        }
        return true
    }
}
