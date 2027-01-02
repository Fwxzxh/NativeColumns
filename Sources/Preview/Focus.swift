import AppKit
import Columns
import SwiftUI

@MainActor
final class FocusMonitor: NSObject {
    var exception: (UInt64, UInt32) -> Bool = { _,_ in false }
    let preferences = Preferences()
    lazy var panel = PreferencesPanel(model: preferences)
    let tabs = TabBars()
    private let border = OutlinePanel()
    private let missionOutline = MissionOutline()
    private var overview = MissionControlOverlays()
    var outlineID: UInt32? { border.isVisible ? UInt32(exactly: border.windowNumber) : nil }
    private let windowID = dlsym(dlopen(nil, RTLD_LAZY), "_AXUIElementGetWindow")
    private var observer: AXObserver?
    private var pid: pid_t?
    private var pending: DispatchWorkItem?
    private var refreshTimer: Timer?
    var permissionChanged: (() -> Void)?
    private var previousTrust = AXIsProcessTrusted()
    var layout: (UInt64) -> Strip? = { _ in nil }
    private var scrolling = false

    // AX resize notifications arrive after the pointer sample. During a drag the
    // divider owns the ring, so a delayed scan must not overwrite its geometry.
    func trackDivider(_ divider: TileDivider) {
        guard !scrolling, !overview.suspended, preferences.outline, border.isVisible,
              let id = border.outlinedID, divider.before.contains(id) || divider.after.contains(id),
              let frame = Window.serverBounds(id) else { return }
        if !border.trackingDivider {
            pending?.cancel()
            border.beginDivider(divider, id: id, gap: CGFloat(preferences.borderGap))
        }
        border.followDivider(frame)
    }

    func finishDivider() {
        guard border.trackingDivider else { return }
        // The last in-flight write has drained. Use the observed frame until
        // the normal focus scan takes over after layout reconciliation.
        if let id = border.outlinedID, let frame = Window.serverBounds(id) { border.followDivider(frame) }
        border.finishDivider()
        schedule(after: 0)
    }

    func setScrolling(_ moving: Bool) {
        let wasScrolling = scrolling
        scrolling = moving
        if moving {
            setDragTarget(nil)
            missionOutline.stop()
            tabs.hide()
            pending?.cancel()
            landingCheck.cancel()
            // A cold start can block the main loop through the first async
            // window move. Withdraw the old panel before submitting that move.
            let cold = firstSlide
            firstSlide = false
            guard !cold, let screen = border.screen, border.beginSlide(preferences: preferences) else {
                border.orderOut(nil)
                return
            }
            // The first async position write can precede the first display tick.
            // Submit the fade now and follow only while the stroke is visible.
            CATransaction.flush()
            slideSampler.start(refreshRate: screen.maximumFramesPerSecond) { [weak self] in
                guard let self else { return }
                guard border.isVisible, border.slideVisible, let id = border.outlinedID,
                      let frame = Window.serverBounds(id) else {
                    slideSampler.stop()
                    border.orderOut(nil)
                    return
                }
                border.followDrag(frame, gap: CGFloat(preferences.borderGap))
            }
        } else {
            slideSampler.stop()
            if wasScrolling {
                border.orderOut(nil)
                menuAnimator.scrollEnded()
            }
            schedule()
        }
    }

    private var firstSlide = true
    private let slideSampler = DividerSampler()
    private let landingCheck = DeferredWork()

    // AX can acknowledge a move before WindowServer publishes the final frame.
    // Check just this window, even when no further AX notification arrives.
    private func verifyLanding(_ id: UInt32) {
        landingCheck.poll(delaysMS: [32, 80, 200]) { [weak self] in
            guard let self, !scrolling, !overview.suspended, !scratchpadAnimating(),
                  !border.trackingDivider, border.isVisible, border.outlinedID == id,
                  NSEvent.pressedMouseButtons == 0, let rect = Window.serverBounds(id) else { return false }
            border.followDrag(rect, gap: CGFloat(preferences.borderGap))
            return true
        }
    }

    private var status: NSStatusItem?

    private let controls = ControlPanel()
    private let menuAnimator = MenuAnimator()
    var scratchpadWindow: (NSRunningApplication) -> UInt32? = { _ in nil }
    var scratchpadApps: () -> [NSRunningApplication] = { [] }
    private var scratchpadActive = false
    private var menuDescription = "NativeColumns"

    private var scratchpadEmpty = false

    func setScratchpadVisibility(_ amount: Double, empty: Bool) {
        guard let button = status?.button else { return }
        menuAnimator.setScratchpadVisibility(amount, on: button, empty: empty)
        guard scratchpadActive != (amount > 0) || scratchpadEmpty != empty else { return }
        scratchpadEmpty = empty
        scratchpadActive = amount > 0
        setDragTarget(nil)
        border.orderOut(nil)
        updateMenuHelp(button)
        if controls.isVisible { refreshControls() }
        schedule()
    }

    private func updateMenuHelp(_ button: NSStatusBarButton) {
        let description = menuDescription + (scratchpadActive ? (scratchpadEmpty ? " · Scratchpad vacío" : " · Scratchpad activo") : "")
        let tip = description + "\nClic derecho para configurar · ⌥ clic para alternar modo"
        if button.toolTip != tip {
            button.toolTip = tip
            button.setAccessibilityLabel(description)
        }
    }

    func scrollMenu(_ desktop: Desktop, focus: UInt32, timing: Timing) {
        guard scrolling, let current = glyphSpace, current.id == desktop.id,
              predictedOrigin == nil, let button = status?.button else { return }
        updateMenu(button, current: current, desktop: desktop, trusted: preferences.trusted, focus: focus, scrollTiming: timing)
    }
    private var glyph: MenuGlyph?
    private var glyphSpace: SpaceInfo?

    private var missingDesktopSince: TimeInterval?

    var menuSnapshot: (UInt64) -> LayoutSnapshot? = { _ in nil }
    private var menuRetry: DispatchWorkItem?
    private var floatingMaps: [UInt64: FloatingMap] = [:]
    private var previewSpace: UInt64?
    private var previewExpiry: DispatchWorkItem?

    private let menuShortcut = MenuShortcut()
    private let landing = DeferredWork()
    private var menuCadence = MenuShortcutCadence()
    private var confirmation: DispatchWorkItem?
    private var predictedOrigin: UInt64?
    private var spaceOutline = SpaceOutline()

    private var animateSpaceOutline: Bool {
        preferences.animateOutline && preferences.motionStyle != .instant
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func spaceLayoutReady() {
        spaceOutline.ready(at: CACurrentMediaTime())
        schedule(after: 0)
    }

    func anticipateMenu(_ number: Int, pressed: CFTimeInterval) {
        guard preferences.trusted, glyphSpace != nil else { return }
        if number != glyphSpace?.number, let button = status?.button {
            menuAnimator.supersedePendingLanding(button)
        }
        let now = CACurrentMediaTime()
        guard let deadline = menuCadence.prediction(pressed: pressed, now: now) else {
            // Coalesce queued shortcuts. Read the real Space outside the tap,
            // including when macOS ignored a shortcut during Mission Control.
            confirmation?.cancel()
            predictedOrigin = nil
            menuRetry?.cancel()
            landing.schedule(after: .milliseconds(0)) { [weak self] in
                guard let self, let button = self.status?.button else { return }
                self.menuAnimator.settleSpaceChange(button)
                self.syncMenuSpace()
            }
            return
        }
        let delay = max(0, deadline - now - 0.20)
        landing.schedule(after: .nanoseconds(Int(delay * 1e9))) { [weak self] in
            guard let self, let button = self.status?.button, CACurrentMediaTime() < deadline else { return }
            let spaces = SpaceInfo.list()
            guard let origin = spaces.first(where: { $0.current }),
                  let target = spaces.first(where: { $0.number == number }),
                  target.id != origin.id, target.id != self.glyphSpace?.id,
                  let desktop = Desktop.onSingleScreen(id: target.id) else { return }
            self.predictedOrigin = origin.id
            if self.animateSpaceOutline {
                self.border.fadeOutForSpaceChange(speed: self.preferences.motionSpeed)
            }
            self.confirmation?.cancel()
            let check = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.predictedOrigin = nil
                self.syncMenuSpace()
                self.schedule(after: 0)
            }
            self.confirmation = check
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: check)
            self.showDestination(button, target, desktop, arrival: deadline)
        }
    }

    private func showDestination(_ button: NSStatusBarButton, _ current: SpaceInfo, _ desktop: Desktop, arrival: CFTimeInterval? = nil) {
        // The first AX scan may contain only the focused window. Allow time
        // for the manager's 200 ms reconciliation *after* the Space arrives.
        previewExpiry?.cancel()
        previewSpace = nil
        if preferences.config.modes[current.key] == .tiling || layout(desktop.id) != nil {
            previewSpace = desktop.id
            let expire = DispatchWorkItem { [weak self] in
                guard let self, self.previewSpace == desktop.id else { return }
                self.previewSpace = nil
                self.schedule(after: 0)
            }
            previewExpiry = expire
            let remaining = max(0, (arrival ?? 0) - CACurrentMediaTime())
            DispatchQueue.main.asyncAfter(deadline: .now() + remaining + 0.4, execute: expire)
        }
        updateMenu(button, current: current, desktop: desktop, trusted: preferences.trusted,
                   focus: layout(desktop.id)?.current, arrival: arrival)
    }

    // App activation can precede the current Space ID by one or two frames.
    // Read the destination independently of AX scans and the layout debounce.
    func syncMenuSpace(attempt: Int = 0) {
        menuRetry?.cancel()
        menuRetry = nil
        guard let button = status?.button, let previous = glyphSpace else { return }
        // Read the ID and ordinal from one WindowServer snapshot.
        if let current = SpaceInfo.list().first(where: { $0.current }),
           let desktop = Desktop.onSingleScreen(id: current.id) {
            if let predictedOrigin {
                if current.id == predictedOrigin { return }
                confirmation?.cancel()
                self.predictedOrigin = nil
                if current.id == previous.id { return }
            }
            if current.id != previous.id {
                showDestination(button, current, desktop)
                // Submit the slide before the manager reconciles shortcuts and AX.
                CATransaction.flush()
                return
            }
        }
        guard attempt < 3 else { return }
        let retry = DispatchWorkItem { [weak self] in self?.syncMenuSpace(attempt: attempt + 1) }
        menuRetry = retry
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(8 << attempt), execute: retry)
    }

    private func updateMenu(_ button: NSStatusBarButton, current: SpaceInfo?, desktop: Desktop?,
                            trusted: Bool, focus: UInt32?, arrival: CFTimeInterval? = nil, scrollTiming: Timing? = nil) {
        if trusted, current?.id == predictedOrigin, predictedOrigin != nil { return }
        let width: CGFloat = MenuGlyph.itemWidth(compact: preferences.compactBar, numbered: preferences.showSpaceNumber)
        if status?.length != width { status?.length = width }
        let number = preferences.showSpaceNumber ? current.map { MenuGlyph.spaceTitle($0.number) } ?? "" : ""
        var selection = focus
        let diagram = desktop.flatMap { desk -> Diagram? in
            let viewport = preferences.config.gaps.box(desk.area)
            if let strip = layout(desk.id) {
                return strip.diagram(frames: frames(desk.id), viewport: viewport)
            }
            if previewSpace == desk.id, let cached = menuSnapshot(desk.id) {
                selection = cached.lastFocused
                return cached.menuDiagram(viewport: viewport, gap: preferences.config.gaps.spacing)
            }
            return nil
        }
        if trusted, let current, current.id == previewSpace, current.id == glyphSpace?.id,
           let previous = glyph?.diagram, (diagram?.count ?? 0) < previous.count { return }
        let map = trusted && diagram == nil ? desktop.flatMap { floatingMaps[$0.id] } : nil
        if let map { selection = map.focus }
        let next = MenuGlyph(diagram: diagram, focus: selection, trusted: trusted,
                             available: desktop != nil, compact: preferences.compactBar, floatingMap: map)
        if next != glyph || glyphSpace?.id != current?.id || menuAnimator.title != number {
            let same = glyph?.diagram.map { old in next.diagram.map { old.sameLayout(as: $0) } ?? false }
                ?? (next.diagram == nil)
            let timing = preferences.menuTiming
            menuAnimator.motion = MenuMotion(timing: timing, diagramMS: Double(timing.slideMS), landingBraking: timing.braking)
            // WindowServer can report the next Space before a queued key
            // reaches the event tap. Never start another full slide over it.
            let now = CACurrentMediaTime()
            var pace = menuCadence.motion(at: now)
            if arrival == nil && menuAnimator.spaceChangeActive && pace == .full { pace = .short }
            menuAnimator.update(button, image: next.image(previousWidth: menuAnimator.image?.size.width), title: number,
                                previous: glyphSpace, current: current, layoutChanged: !same,
                                style: next.canAnimate(from: glyph) ? preferences.motionStyle : .instant, speed: preferences.motionSpeed,
                                reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                                floating: next.floating, arrival: arrival, pace: pace,
                                fromGlyph: glyph, toGlyph: next, scrollTiming: scrollTiming)
            glyph = next
        }
        glyphSpace = current
    }

    var frames: (UInt64) -> [UInt32:CGRect] = { _ in [:] }
    var quickCommand: ((Command) -> Void)?
    var menuEdit: ((WindowAction) async throws -> Void)?

    @objc private func menuClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            show()
            return
        }
        if event?.modifierFlags.contains(.option) == true {
            controls.dismiss()
            preferences.toggle?()
            return
        }
        if controls.isVisible { controls.dismiss(); return }
        refresh()
        presentControls(sender)
    }

    private func presentControls(_ sender: NSStatusBarButton, message: String? = nil) {
        let desktop = Desktop.current()
        let trusted = AXIsProcessTrusted()
        var floating: [Window] = []
        let windows = trusted ? desktop.map { Window.scan($0, onFloating: { floating.append($0) }) } ?? [] : []
        let focus = trusted ? Window.focusedID() : nil
        let spaces = SpaceInfo.list()
        guard desktop?.id == spaces.first(where: \.current)?.id else { return }
        let items = (windows + floating).map { window in
            MenuWindow(record: window.record, name: window.app.localizedName ?? "Ventana",
                       icon: window.app.icon, title: attribute(window.ax, kAXTitleAttribute) as? String,
                       detached: exception(window.record.space, window.id))
        }
        let live = Set(items.map(\.id))
        var strip = desktop.flatMap { layout($0.id) }
        if let order = strip?.order { strip?.update(windows: order.filter(live.contains), focused: focus) }
        let map = desktop.flatMap { desk in
            strip?.diagram(frames: frames(desk.id), viewport: preferences.config.gaps.box(desk.area))
        }
        let occupied = Set(spaces.filter { space in
            if space.current { return !items.isEmpty }
            return layout(space.id)?.order.isEmpty == false || menuSnapshot(space.id)?.lastFocused != nil
                || floatingMaps[space.id]?.windows.isEmpty == false
        }.map(\.id))
        let view = ControlView(keyboard: preferences.keyboard, spaces: spaces, occupied: occupied,
                               trusted: trusted, available: desktop != nil, diagram: map,
                               columns: strip?.columnInfo ?? [], windows: items, focus: focus,
                               motionWarnings: EnhancedUI.shared.warnings(windows, diagram: map),
                               message: message, accent: Color(nsColor: preferences.accent.color),
                               scratchpadApps: scratchpadApps(), scratchpadActive: scratchpadActive,
                               scratchpadPinned: preferences.scratchpadPinned) {
            [weak self, weak sender] action in
            guard let self, let sender else { return }
            switch action {
            case .settings: self.show()
            case .visit(let target):
                self.controls.visit(target) { [weak self, weak sender] reason in
                    guard let self, let sender, desktop?.isCurrent == true else { return }
                    self.presentControls(sender, message: reason)
                }
            case .scratchpadAdd(let record):
                guard let desktop, desktop.isCurrent,
                      let live = try? Window.inventory(desktop), live.contains(where: { $0.1.matches(record) }) else {
                    self.refreshControls()
                    return
                }
                self.controls.dismiss()
                Task { @MainActor [weak self, weak sender] in
                    guard let self, let sender, desktop.isCurrent else { return }
                    do { _ = try ActionPort.scratchpad?(.add, record.id) }
                    catch { self.presentControls(sender, message: (error as? AgentError)?.message ?? "No se pudo añadir la app.") }
                }
            case .command(let command):
                let refreshPanel = command == .toggleFloating || command == .fullWidth
                if !refreshPanel { self.controls.dismiss() }
                if command != .quit && command != .navigator && command != .scratchpad {
                    guard let desktop, desktop.isCurrent,
                          command == .toggleLayout || Window.focusedID() == focus else { NSSound.beep(); return }
                }
                self.quickCommand?(command)
                if refreshPanel && self.controls.isVisible { self.presentControls(sender) }
            case .edit(let operation):
                guard let desktop, desktop.isCurrent else { self.refreshControls(); return }
                let request = WindowAction(space: desktop.id, current: true, operation: operation,
                                           targets: items.filter { operation.ids.contains($0.id) }.map(\.record))
                let keepOpen: Bool
                switch operation {
                case .move, .focus: keepOpen = false
                case .floating, .arrange: keepOpen = true
                }
                if !keepOpen { self.controls.dismiss() }
                Task { @MainActor [weak self, weak sender] in
                    guard let self, let sender, desktop.isCurrent else { return }
                    do {
                        try await self.menuEdit?(request)
                        if keepOpen && self.controls.isVisible && desktop.isCurrent {
                            self.presentControls(sender)
                        }
                    } catch {
                        guard desktop.isCurrent else { return }
                        let reason = (error as? AgentError)?.message ?? "No se pudo completar la acción."
                        self.presentControls(sender, message: reason)
                    }
                }
            }
        }
        guard desktop?.id == Desktop.currentID() else { return }
        controls.present(view, from: sender)
    }

    @objc func togglePanel() {
        controls.dismiss()
        if panel.isVisible { panel.close() } else { show() }
    }

    func start() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = status?.button {
            button.wantsLayer = true
            button.target = self
            button.action = #selector(menuClick(_:))
            button.sendAction(on:[.leftMouseUp,.rightMouseUp])
            button.imagePosition = .imageTrailing
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(outlineOcclusionChanged),
            name: NSWindow.didChangeOcclusionStateNotification, object: border)
        gestureMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.gesture, .swipe]) { [weak self] event in
            guard event.type == .swipe || event.touches(matching: .touching, in: nil).count >= 3 else { return }
            self?.watchEntry()
        }
        menuShortcut.start(self)
        preferences.redraw = { [weak self] in self?.refresh() }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(activated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(changed(_:)), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(panelClosed), name: NSWindow.willCloseNotification, object: panel)
        show()
    }

    @objc private func panelClosed() {
        preferences.title = ""
    }

    func show() {
        controls.dismiss()
        panel.orderFrontRegardless()
        preferences.verifyAccess()
    }

    private func updateTimer(fallback: Bool) {
        let interval: Double = fallback && preferences.outline ? 0.25 : (panel.isVisible ? 1 : 0)
        guard interval != (refreshTimer?.timeInterval ?? 0) else { return }
        refreshTimer?.invalidate()
        refreshTimer = nil
        guard interval > 0 else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if interval < 1 || !self.panel.isVisible || self.preferences.trusted != AXIsProcessTrusted() {
                    self.refresh()
                }
            }
        }
    }

    private func refreshControls() {
        controls.refreshAfterSwitch { [weak self] in
            guard let self, let button = self.status?.button else { return }
            self.presentControls(button)
        }
    }

    @objc private func activated() {
        setDragTarget(nil)
        border.finishDivider()
        refreshControls()
        if scratchpadActive, !scratchpadEmpty, !scratchpadAnimating(), !overview.suspended,
           !scrolling, let app = NSWorkspace.shared.frontmostApplication,
           let id = scratchpadWindow(app), let rect = Window.serverBounds(id) {
            // Show the known window immediately, then reconcile AX focus and Z order.
            border.draw(rect, id: id, owner: app.processIdentifier, windowAbove: nil, preferences: preferences)
            CATransaction.flush()
            verifyLanding(id)
            schedule(after: 0)
            return
        }
        border.orderOut(nil)
        schedule()
    }

    @objc private func changed(_ notification: Notification) {
        landingCheck.cancel()
        setDragTarget(nil)
        if notification.name == NSWorkspace.activeSpaceDidChangeNotification {
            spaceOutline.begin()
            if let id = Desktop.currentID() { menuAnimator.confirmLanding(on: id) }
        }
        tabs.clear()
        refreshControls()
        border.orderOut(nil)
        schedule(after: 0.04)
    }

    func schedule(after delay: Double = 0.025) {
        guard !scrolling, !border.trackingDivider else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func follow(_ next: pid_t?) {
        guard next != pid else { return }
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        pid = nil
        guard let next, AXObserverCreate(next, { _,_,name,context in
            guard let context else { return }
            let monitor = Unmanaged<FocusMonitor>.fromOpaque(context).takeUnretainedValue()
            let geometry = name as String == kAXMovedNotification || name as String == kAXResizedNotification
            MainActor.assumeIsolated {
                if geometry && monitor.dragTarget != nil && NSEvent.pressedMouseButtons & 1 != 0 {
                    monitor.dragEvent()
                    // Leave the pending activation scan intact during a change of focus.
                    if monitor.dragDisplay != nil || !monitor.border.isVisible { return }
                }
                monitor.schedule()
            }
        }, &observer) == .success, let observer else { return }
        pid = next
        let app = AXUIElementCreateApplication(next)
        AXUIElementSetMessagingTimeout(app, 0.2)
        for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
                     kAXMovedNotification, kAXResizedNotification, kAXTitleChangedNotification,
                     kAXWindowMiniaturizedNotification, kAXUIElementDestroyedNotification] {
            AXObserverAddNotification(observer, app, name as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func focusedWindow(_ owner: pid_t) -> AXUIElement? {
        guard preferences.trusted else { return nil }
        let root = AXUIElementCreateApplication(owner)
        AXUIElementSetMessagingTimeout(root, 0.2)
        guard let value = attribute(root, kAXFocusedWindowAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    nonisolated static func freeWindow(_ facts: WindowFacts, mode: WindowMode, tiledDesktop: Bool) -> Bool {
        guard facts.layer == 0, facts.role == kAXWindowRole, facts.subrole == kAXStandardWindowSubrole,
              !facts.modal, !facts.child, !facts.fullscreen, !facts.minimized, facts.movable != false else { return false }
        return mode == .floating || (!tiledDesktop && mode == .tiled)
    }

    private var dragTarget: UInt32?
    private var dragMonitor: Any?
    private var dragDisplay: CADisplayLink?
    private var dragID: UInt32?
    private var lastDragFrame: CGRect?
    private let dragSampler = DividerSampler()
    private var lastDragMove: CFTimeInterval?


    private func setDragTarget(_ id: UInt32?) {
        guard dragTarget != id else { return }
        dragTarget = id
        stopDragTracking()
        if let dragMonitor { NSEvent.removeMonitor(dragMonitor) }
        dragMonitor = nil
        guard id != nil else { return }
        // Some apps send AXMoved only after the mouse is released.
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self else { return }
            if event.type == .leftMouseUp {
                if dragDisplay != nil { sampleDrag() }
            } else { dragEvent() }
        }
    }

    private func dragEvent() {
        if dragDisplay == nil { startDragTracking() }
        else { sampleDrag() }
    }

    private func startDragTracking() {
        guard dragDisplay == nil, let id = dragTarget, preferences.outline,
              !scrolling, !overview.suspended, !scratchpadAnimating(), !border.trackingDivider,
              border.isVisible, border.outlinedID == id, let screen = border.screen else { return }
        let link = screen.displayLink(target: self, selector: #selector(sampleDrag))
        let fps = Float(screen.maximumFramesPerSecond)
        if fps > 60 {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: fps, preferred: fps)
        }
        dragID = id
        dragDisplay = link
        link.add(to: .main, forMode: .common)
        sampleDrag()
    }

    private func stopDragTracking() {
        stopDragBurst()
        lastDragFrame = nil
        dragDisplay?.invalidate()
        dragDisplay = nil
        dragID = nil
    }

    private func stopDragBurst() {
        dragSampler.stop()
        lastDragMove = nil
    }

    // The mouse event may arrive before the other process commits the move.
    // Bridge that gap only during actual window motion. Never extrapolate
    // from the cursor, which can overshoot on a reversal or a clamped edge.
    private func followMovingWindow() {
        let running = lastDragMove != nil
        lastDragMove = CACurrentMediaTime()
        guard !running, let screen = border.screen else { return }
        dragSampler.start(refreshRate: screen.maximumFramesPerSecond) { [weak self] in
            guard let self, let lastDragMove else { return }
            if CACurrentMediaTime() - lastDragMove > 0.04 { stopDragBurst() }
            else { sampleDrag() }
        }
    }

    @objc private func sampleDrag() {
        guard let id = dragID, border.isVisible, border.outlinedID == id,
              !scrolling, !overview.suspended, !scratchpadAnimating(), !border.trackingDivider,
              let rect = Window.serverBounds(id) else {
            stopDragTracking()
            schedule(after: 0)
            return
        }
        let released = NSEvent.pressedMouseButtons & 1 == 0
        if rect != lastDragFrame || released {
            border.followDrag(rect, gap: CGFloat(preferences.borderGap))
            if lastDragFrame != nil && !released { followMovingWindow() }
            lastDragFrame = rect
        }
        if released {
            stopDragTracking()
            schedule(after: 0)
        }
    }

    // Occlusion can arrive after the first part of a trackpad swipe. During
    // multi-finger contact, check just the outlined window, without AX scans.
    private var gestureMonitor: Any?
    private var entryDisplay: CADisplayLink?
    private var entryDeadline: CFTimeInterval = 0

    private func watchEntry() {
        guard !scrolling, !overview.suspended, border.isVisible,
              let screen = border.screen, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        entryDeadline = CACurrentMediaTime() + 0.3
        guard entryDisplay == nil else { return }
        let link = screen.displayLink(target: self, selector: #selector(checkEntry))
        entryDisplay = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func checkEntry() {
        guard CACurrentMediaTime() < entryDeadline, !scrolling, !overview.suspended,
              border.isVisible, let id = border.outlinedID else {
            entryDisplay?.invalidate()
            entryDisplay = nil
            return
        }
        if MissionOutline.isShrinking(id) { refresh() }
    }

    // A swipe can leave the same app, window and Space active, with no AX event.
    @objc private func outlineOcclusionChanged() {
        guard border.isVisible, !border.occlusionState.contains(.visible), !overview.suspended else { return }
        schedule(after: 0)
    }

    var scratchpadAnimating: () -> Bool = { false }

    private func refresh() {
        guard !scrolling, !border.trackingDivider else { return }
        if scratchpadAnimating() {
            schedule(after: 0.032)
            return
        }
        let desktop = Desktop.current()
        // Mission Control can report no current desktop between two valid ones.
        // Keep the previous diagram briefly so the incoming direction survives.
        if desktop == nil, glyphSpace != nil {
            let now = CACurrentMediaTime()
            let since = missingDesktopSince ?? now
            missingDesktopSince = since
            if now - since < 0.25 {
                schedule(after: 0.05)
                return
            }
        } else { missingDesktopSince = nil }
        let trusted = AXIsProcessTrusted()
        if previousTrust != trusted {
            previousTrust = trusted
            permissionChanged?()
        }
        if preferences.trusted != trusted {
            preferences.trusted = trusted
            preferences.checkedAt = Date()
        }
        if preferences.available != (desktop != nil) { preferences.available = desktop != nil }
        let strip = desktop.flatMap { layout($0.id) }
        let needsRows = overview.suspended || (desktop != nil && (preferences.outline || panel.isVisible || trusted))
        let rows = needsRows ? CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
            as? [[String: Any]] ?? [] : []
        var nextDragTarget: UInt32?
        defer {
            setDragTarget(nextDragTarget)
            if nextDragTarget != nil && NSEvent.pressedMouseButtons & 1 != 0 { startDragTracking() }
        }
        let wasSuspended = overview.suspended
        if let screen = NSScreen.screens.first,
           overview.shouldHideBorder(rows: rows, screen: screen.frame.size, now: CACurrentMediaTime(),
                               bundle: { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }) {
            let enteringID = border.isVisible ? border.outlinedID : nil
            missionOutline.update(strip, rows: rows, screen: screen, preferences: preferences,
                                  enteringID: enteringID)
            border.orderOut(nil)
            tabs.hide()
            schedule(after: overview.retryDelay)
            return
        }
        defer { missionOutline.stop() }
        if overview.finishing {
            // Keep the tabs out until the Dock clears. Refresh AX focus again
            // on completion, even when the swipe stays in the same app.
            schedule(after: overview.retryDelay)
        } else if trusted, let desktop, let strip {
            tabs.sync(strip, frames: frames(desktop.id), desktop: desktop, preferences: preferences)
        } else { tabs.clear() }
        let active = strip != nil
        if preferences.managed != active { preferences.managed = active }
        let statusText = !trusted ? "Falta Accesibilidad" : (active && preferences.arrows ? "Flechas activas" : "Flechas inactivas")
        let tiled = trusted && active
        let mode = tiled ? "Tiling" : "Flotante"
        let panelTitle = "NativeColumns · " + mode + " · " + statusText
        let floatingRows = trusted && !active && desktop != nil ? rows : nil
        var focusedID: UInt32?
        defer {
            if let button = status?.button {
                if let desktop, let floatingRows {
                    floatingMaps[desktop.id] = FloatingMap.read(floatingRows, area: desktop.area,
                                                                 focus: focusedID, contains: desktop.contains)
                }
                let current = desktop.flatMap { active in
                    preferences.spaces.first { $0.id == active.id } ?? SpaceInfo.list().first { $0.id == active.id }
                }
                let label = current.map { "Escritorio \($0.number) · " } ?? ""
                updateMenu(button, current: current, desktop: desktop, trusted: trusted, focus: focusedID)
                let position = focusedID.flatMap { glyph?.diagram?.tabPosition(for: $0) }
                let count = glyph?.floatingMap.map { $0.windows.count == 1 ? " · 1 ventana" : " · \($0.windows.count) ventanas" } ?? ""
                menuDescription = label + panelTitle + count + (position.map { " · Pestaña \($0.index) de \($0.count)" } ?? "")
                updateMenuHelp(button)
            }
        }
        if panel.title != panelTitle { panel.title = panelTitle }
        var bundle = ""
        defer { if preferences.ruleBundle != bundle { preferences.ruleBundle = bundle } }
        var diagnosis = "Sin ventana compatible"
        var manual: Bool?
        defer { if preferences.windowFloating != manual { preferences.windowFloating = manual } }
        defer {
            if preferences.diagnosis != diagnosis { preferences.diagnosis = diagnosis }
        }
        var fallback = false
        defer { updateTimer(fallback: fallback) }
        guard let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular,
              app.processIdentifier != getpid() else {
            follow(nil)
            preferences.name = ""
            preferences.icon = nil
            preferences.title = ""
            border.orderOut(nil)
            return
        }
        let owner = app.processIdentifier
        if preferences.name != app.localizedName || preferences.icon == nil {
            preferences.name = app.localizedName ?? ""
            preferences.icon = app.icon
        }
        follow(trusted ? owner : nil)
        let ax = focusedWindow(owner)
        let title = panel.isVisible ? ax.flatMap { attribute($0, kAXTitleAttribute) as? String } ?? "" : ""
        if preferences.title != title { preferences.title = title }

        var id: UInt32 = 0
        if let ax, let symbol = windowID,
           unsafeBitCast(symbol, to: AXID.self)(ax, &id) != 0 { id = 0 }
        if id != 0, !active || strip?.order.contains(id) == true { focusedID = id }
        guard let desktop, preferences.outline || panel.isVisible
        else { border.orderOut(nil); return }
        fallback = (active || panel.isVisible) && (id == 0 || observer == nil)
        // WindowServer returns visible windows front to back, even without AX.
        for (index, row) in rows.enumerated() {
            guard row["kCGWindowOwnerPID"] as? pid_t == owner,
                  let layer = row["kCGWindowLayer"] as? Int, id != 0 || layer == 0,
                  id == 0 || row["kCGWindowNumber"] as? UInt32 == id,
                  let dict = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: dict),
                  frame.width > 0, frame.height > 0, frame.intersects(desktop.area)
            else { continue }
            var facts: WindowFacts?
            var result = Window.decision(app, ax, layer: layer, area: desktop.area, size: frame.size, id: id,
                                         inspect: { facts = $0 })
            if result.mode == .tiled, let number = row["kCGWindowNumber"] as? UInt32, !desktop.contains(number) {
                result = Decision(.ignored, "Ventana compartida entre escritorios")
            }
            if trusted, id != 0, result.mode == .tiled || result.mode == .floating {
                bundle = app.bundleIdentifier?.lowercased() ?? ""
            }
            if active, trusted, id != 0, result.mode == .tiled { manual = exception(desktop.id, id) }
            if (result.mode == .tiled || result.mode == .floating) && exception(desktop.id, id) {
                result = Decision(.floating, "Excepción de esta ventana")
            }
            diagnosis = !trusted && result.mode == .deferred
                ? "Pendiente · Se requiere Accesibilidad"
                : result.mode.rawValue + " · " + result.reason
            let visible = Set(rows.compactMap { row -> UInt32? in
                guard row["kCGWindowLayer"] as? Int == 0,
                      let rect = row["kCGWindowBounds"] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: rect),
                      bounds.intersects(desktop.area) else { return nil }
                return row["kCGWindowNumber"] as? UInt32
            })
            let freeWindow = scratchpadActive
                ? !scratchpadEmpty && layer == 0 && scratchpadApps().contains(app)
                : facts.map { Self.freeWindow($0, mode: result.mode, tiledDesktop: active) } == true
            let showBorder = freeWindow || (!scratchpadActive &&
                strip?.showsFocusBorder(for: id, mode: result.mode, onScreen: visible) == true)
            if trusted, id != 0, showBorder {
                // AX can briefly identify the previous Space's window before
                // the manager has reconciled the destination layout.
                guard predictedOrigin != desktop.id else { return }
                let phase = spaceOutline.draw(at: CACurrentMediaTime())
                if phase == .waiting && animateSpaceOutline { return }
                let above = index > 0 ? rows[index - 1]["kCGWindowNumber"] as? UInt32 : nil
                let arriving = !border.isVisible || border.outlinedID != id
                border.draw(frame, id: id, owner: owner, windowAbove: above, preferences: preferences,
                            restoring: wasSuspended, spaceArrival: phase == .arrival)
                if arriving && border.isVisible { verifyLanding(id) }
                if freeWindow && border.isVisible { nextDragTarget = id }
            } else {
                border.orderOut(nil)
            }
            return
        }
        border.orderOut(nil)
    }
}
