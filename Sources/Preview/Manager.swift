import AppKit
import Carbon.HIToolbox
import Columns

struct SpaceArrow {
    let command: Command
    let space: UInt64
    let generation: Int
    let event: Double

    func valid(on destination: UInt64?, generation current: Int, now: Double) -> Bool {
        space == destination && generation == current && now >= event && now - event < 0.5
    }
}

@MainActor
final class Manager: NSObject, ApplicationRuntime {
    private lazy var monitor = FocusMonitor()
    private var requestQuit: (() -> Void)?

    func showPanel() { monitor.show() }

    private var keyboard: KeyboardModel { monitor.preferences.keyboard }
    private let hotkeys = HotkeyRegistry()
    private var desktopNavigation = false
    // nil delegates to the desktop. An empty or single-app scratchpad needs no arrows.
    private var scratchpadNavigation: Bool?
    private lazy var scratchpad = Scratchpad(preferences: monitor.preferences, visibility: { [weak self] amount, empty in
        self?.monitor.setScratchpadVisibility(amount, empty: empty)
    }) { [weak self] window in
        self?.activateWindow(window, reason: "scratchpad")
    }
    private let transfer = WindowTransfer()
    private var movingWindow = false
    private var watchingKeys: Timer?
    private let focusWatch = FocusWatch()
    private let animation = ScrollAnimation()
    private let arrowFocus = ArrowFocus()
    private let discovery = WindowDiscovery<Window>()
    private let focusScheduler = FocusScheduler()
    private var diagramFrames: [UInt64:[UInt32:CGRect]] = [:]
    private var layouts: [UInt64: Strip] = [:]
    private var journal = Journal()
    private let snapshotWork = DeferredWork()
    private var settings: WorkspaceConfig { monitor.preferences.config }

    private func snapshot(_ id: UInt64) {
        guard let strip = layouts[id], !strip.order.isEmpty else { return }
        journal.capture(strip, in: id)
    }

    private func flushLayouts() {
        snapshotWork.cancel()
        for id in layouts.keys { snapshot(id) }
        _ = save()
    }

    func shutdown() {
        if let optionMonitor { NSEvent.removeMonitor(optionMonitor) }
        warmup?.cancel()
        arrowFocus.cancel()
        dividers.stop()
        focusWatch.stop()
        scratchpad.shutdown()
        animation.cancel()
        flushLayouts()
    }

    private func write(_ change: (inout WorkspaceConfig) throws -> Void) -> Bool {
        do {
            monitor.preferences.config = try Configuration.edit(change)
            Window.gaps = settings.gaps
            Window.rules = settings.rules ?? []
            return true
        } catch { NSSound.beep(); return false }
    }

    private func selectMode(_ info: SpaceInfo, _ mode: LayoutMode) {
        guard write({ $0.modes[info.key] = mode }) else { return }
        if Desktop.currentID() == info.id { syncNavigation() }
        monitor.schedule()
    }

    @objc private func reloadConfig() {
        guard let next = try? Configuration.load() else { NSSound.beep(); return }
        let old = settings
        monitor.preferences.config = next
        Window.gaps = next.gaps
        Window.rules = next.rules ?? []
        let current = SpaceInfo.list().first { $0.current }
        if old.rules != next.rules || old.gaps != next.gaps || current.map({ old.modes[$0.key] != next.modes[$0.key] }) == true {
            syncNavigation()
        }
    }

    private func updateGaps(_ gaps: Gaps) {
        guard write({ $0.gaps = gaps }) else { return }
        syncNavigation()
    }

    private let journalStore = JournalStore(file: Configuration.directory.appendingPathComponent("frames.json"))
    private let layoutWork = DeferredWork()
    private var managedOwners: Set<pid_t> = []
    private lazy var windowObservers = WindowObserverRegistry { [weak self] event in
        self?.handleWindowEvent(event)
    }
    private let scans = ScanCoordinator()
    private var spaceGeneration = 0
    private var pendingArrow: SpaceArrow?
    private var transitionTarget: UInt64?
    private var optionMonitor: Any?
    private var warmup: Task<Void, Never>?
    private var warmupID = 0

    private func prepareNavigation(on desktop: Desktop) {
        guard discovery.cache.candidates(on: desktop) != nil else { return }
        warmup?.cancel()
        warmupID &+= 1
        let token = warmupID
        let revision = discovery.cache.revision
        let area = desktop.area
        let generation = spaceGeneration
        warmup = Task { [weak self] in
            let snapshot = await Task.detached(priority: .userInitiated) {
                NavigationSnapshot.read(in: area)
            }.value
            guard let self, !Task.isCancelled, token == warmupID, generation == spaceGeneration,
                  discovery.cache.revision == revision, !animation.isRunning,
                  scratchpadNavigation == nil, desktop.isCurrent else { return }
            discovery.validate(snapshot, desktop: desktop, revision: revision)
        }
    }

    private func optionPressed() {
        guard desktopNavigation, scratchpadNavigation == nil, spaceSync == nil,
              !animation.isRunning, !movingWindow, discovery.cache.expired,
              let desktop = Desktop.current(), desktop.id == lastSpace else { return }
        prepareNavigation(on: desktop)
    }

    private var spaceSync: DispatchWorkItem?
    private var spaceFocus = SpaceFocus()
    private var lastIDs: [UInt32] = []
    private var lastSpace: UInt64? {
        didSet { if lastSpace == nil { dividers.stop() } }
    }
    private let dividers = DividerController()

    private var activity: RuntimeActivity {
        RuntimeActivity(movingWindow: movingWindow, switchingSpace: spaceSync != nil,
                        animating: animation.isRunning, pendingHandoff: animation.handoff != nil,
                        focus: focusScheduler.changePending, layout: layoutWork.isPending,
                        scan: scans.isPending, returnFocus: focusScheduler.recoveryPending)
    }

    func start(onQuit: @escaping () -> Void) throws(StartupError) {
        do { journal = try journalStore.load() }
        catch { throw .journal }
        guard registerKeys() else { throw .hotkeys }
        requestQuit = onQuit
        scratchpad.navigationChanged = { [weak self] enabled in
            guard let self, scratchpadNavigation != enabled else { return }
            scratchpadNavigation = enabled
            updateNavigation()
        }
        dividers.enabled = { [weak self] in
            guard let self else { return false }
            return !animation.isRunning && !movingWindow && spaceSync == nil && !scratchpad.animating
        }
        dividers.updateOutline = { [weak self] divider in
            self?.monitor.trackDivider(divider)
        }
        dividers.finishOutline = { [weak self] in self?.monitor.finishDivider() }
        dividers.commit = { [weak self] desktop, divider, delta in
            guard let self, lastSpace == desktop.id, desktop.isCurrent else { return }
            layouts[desktop.id]?.resize(divider, by: delta, box: settings.gaps.box(desktop.area),
                                        gap: settings.gaps.spacing)
            discovery.cache.invalidate()
            run(.tile)
        }
        keyboard.replace = { [weak self] binding in
            guard let self else { throw AgentError.usage }
            try self.hotkeys.replace(binding)
        }
        keyboard.refresh = { [weak self] in self?.refreshKeyboard(force: true) }
        keyboard.send = { [weak self] in self?.sendWindow($0) }
        if #available(macOS 27, *) {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(testTransfer(_:)),
                                                                name: MissionTransfer.probe, object: nil)
        }
        refreshKeyboard(force: true)
        watchingKeys = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshKeyboard(force: false) }
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(spaceChanged(_:)), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(applicationActivated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(processExited(_:)),
                           name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        for name in [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            center.addObserver(self, selector: #selector(schedule), name: name, object: nil)
        }
        animation.onHandoffCancelled = { [weak self] in self?.schedule() }
        animation.onHandoff = { [weak self] in self?.completeHandoff($0) }
        animation.stateChanged = { [weak self] moving in
            self?.arrowFocus.setMoving(moving)
            self?.monitor.setScrolling(moving)
        }
        animation.onPositionFailure = { [weak self] in self?.schedule() }
        monitor.frames = { [weak self] space in self?.diagramFrames[space] ?? [:] }
        monitor.quickCommand = { [weak self] command in self?.run(command) }
        monitor.menuEdit = { [weak self] request in
            guard let self else { return }
            // Mission Control on macOS 27 can only drag the foreground window.
            if #available(macOS 27, *), case let .move(id, _) = request.operation,
               Window.focusedID() != id {
                _ = try applyAction(WindowAction(space: request.space, current: true,
                                                operation: .focus(id), targets: request.targets))
                for _ in 0..<15 {
                    try await Task.sleep(for: .milliseconds(40))
                    guard Desktop.currentID() == request.space else { throw AgentError.changed }
                    if Window.focusedID() == id && !animation.isRunning { break }
                }
                guard Window.focusedID() == id, !animation.isRunning else { throw AgentError.windowChanged }
            }
            _ = try applyAction(request)
        }
        monitor.tabs.choose = { [weak self] item in
            guard let self, self.spaceSync == nil,
                  self.layouts[item.space]?.tabGroups.contains(where: { $0.ids.contains(item.id) }) == true,
                  self.journal.exceptions?.contains(where: { $0.matches(item) }) != true else { return }
            self.focusFromMenu(item)
        }
        monitor.layout = { [weak self] space in self?.layouts[space] }
        monitor.menuSnapshot = { [weak self] space in self?.journal.snapshots?[space] }
        monitor.preferences.quit = { [weak self] in self?.quit() }
        monitor.preferences.toggleWindow = { [weak self] in self?.run(.toggleFloating) }
        monitor.preferences.toggle = { [weak self] in
            guard let self, let desktop = Desktop.current() else { return }
            self.run(self.layouts[desktop.id] == nil ? .tile : .restore)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(spaceChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        monitor.permissionChanged = { [weak self] in
            self?.discovery.cache.removeAll()
            self?.animation.cancel()
            EnhancedUI.shared.recover()
            PasskeyCapture.shared.refresh()
            self?.updateSendKeys()
            self?.syncNavigation()
        }
        monitor.preferences.selectMode = { [weak self] in self?.selectMode($0,$1) }
        monitor.preferences.updateGaps = { [weak self] in self?.updateGaps($0) }
        monitor.preferences.refreshSpaces = { SpaceInfo.list() }
        monitor.exception = { [weak self] space,id in
            self?.journal.exceptions?.contains { $0.space == space && $0.id == id } == true
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(reloadConfig),
            name: Configuration.changed, object: nil)
        do { monitor.preferences.config = try Configuration.load() }
        catch { throw .configuration }
        Window.gaps = settings.gaps
        Window.rules = settings.rules ?? []
        Window.originalSize = { [weak self] id, app in
            self?.journal.entries.first {
                $0.id == id && $0.pid == app.processIdentifier && $0.launch == app.launchDate
            }?.frame.size
        }
        monitor.preferences.saveRules = { [weak self] previous, rules in
            guard let self else { return false }
            guard self.write({ config in
                guard (config.rules ?? []) == previous else { throw CocoaError(.fileWriteFileExists) }
                config.rules = rules
            }) else {
                self.reloadConfig()
                return false
            }
            self.animation.cancel()
            self.syncNavigation()
            return true
        }
        EnhancedUI.shared.recover()
        LayoutPort.start { [weak self] in
            guard let self, let id = Desktop.currentID() else { return nil }
            let activity = self.activity
            return LayoutState(space: id, strip: self.layouts[id], frames: self.diagramFrames[id] ?? [:],
                               animating: activity.animating, busy: activity.busy, outlineID: self.monitor.outlineID)
        }
        ActionPort.scratchpad = { [weak self] request, id in
            guard let self, !self.movingWindow, self.spaceSync == nil else { throw AgentError.changed }
            let result = try self.scratchpad.perform(request, id: id)
            if request != .status {
                self.discovery.cache.invalidate()
                self.schedule()
            }
            return result
        }
        ActionPort.start(preferences: monitor.preferences) { [weak self] action in
            guard let self else { throw AgentError.changed }
            return try self.applyAction(action)
        }
        PasskeyCapture.shared.navigating = { [weak self] in self?.animation.navigation != nil }
        PasskeyCapture.shared.start()
        monitor.scratchpadWindow = { [weak self] in self?.scratchpad.activeMember($0) }
        monitor.scratchpadApps = { [weak self] in self?.scratchpad.apps ?? [] }
        monitor.scratchpadAnimating = { [weak self] in self?.scratchpad.animating == true }
        optionMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard event.modifierFlags.intersection([.option, .control, .command, .shift]) == .option else { return }
            MainActor.assumeIsolated { self?.optionPressed() }
        }
        monitor.start()
        scratchpad.refreshShade()
        syncNavigation()
    }


    func registerKeys() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var hot = EventHotKeyID()
            guard let context, let event,
                  GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hot) == noErr else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<Manager>.fromOpaque(context).takeUnretainedValue()
            if hot.signature == HotkeyRegistry.sendSignature, let target = SpaceTarget(rawValue: Int(hot.id)) {
                MainActor.assumeIsolated {
                    guard manager.scratchpadNavigation == nil, manager.hotkeys.canSend(target) else { return }
                    manager.sendWindow(target)
                }
                return noErr
            }
            guard hot.signature == HotkeyRegistry.signature, let command = Command(rawValue: hot.id)
            else { return OSStatus(eventNotHandledErr) }
            let received = ProcessInfo.processInfo.systemUptime
            let timestamp = received - max(0, GetCurrentEventTime() - GetEventTime(event))
            MainActor.assumeIsolated {
                if manager.scratchpadNavigation != nil {
                    if ScratchpadNavigation.commands.contains(command) {
                        manager.scratchpad.navigate(command)
                        return
                    }
                    if Shortcut.navigation.contains(where: { $0.command == command }) ||
                        [.tile, .restore, .toggleLayout, .toggleFloating, .navigator].contains(command) { return }
                }
                if command == .left || command == .right {
                    manager.arrow(command, event: timestamp, received: received)
                } else { manager.run(command) }
            }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        guard status == noErr else { return false }
        _ = register(Shortcut.global)
        return true
    }

    private var pendingMenu: (Desktop, UInt32)?

    private func arrow(_ command: Command, event: Double, received: Double) {
        guard !movingWindow, !dividers.dragging else { return }
        if spaceSync != nil {
            if pendingArrow == nil, let target = transitionTarget, Desktop.currentID() == target {
                pendingArrow = SpaceArrow(command: command, space: target, generation: spaceGeneration, event: event)
            }
            return
        }
        guard desktopNavigation, let desktop = Desktop.current() else { return }
        if desktop.id != lastSpace {
            // WindowServer can change Space before NSWorkspace posts the
            // notification. Bind the arrow to exactly the next generation.
            let next = spaceGeneration &+ 1
            if pendingArrow?.valid(on: desktop.id, generation: next, now: received) != true {
                pendingArrow = SpaceArrow(command: command, space: desktop.id, generation: next, event: event)
            }
            return
        }
        pendingArrow = nil
        run(command, eventTime: event, arrowDesktop: desktop)
        Performance.shared.record(event: event, received: received)
        animation.startFirstFrame(for: event)
        if let (desktop, focus) = pendingMenu {
            pendingMenu = nil
            Performance.shared.measure(.menuUpdate, enabled: true) {
                monitor.scrollMenu(desktop, focus: focus, timing: animation.timing)
            }
        }
    }

    private func register(_ bindings: [Shortcut]) -> Bool {
        let failed = hotkeys.register(bindings.map { keyboard.resolved($0) }, reserved: keyboard.system.reserved)
        publishConflicts(failed, for: bindings)
        return failed.isEmpty
    }

    private func publishConflicts(_ failed: Set<Command>, for bindings: [Shortcut]) {
        let conflicts = keyboard.conflicts.subtracting(bindings.map(\.command)).union(failed)
        if conflicts != keyboard.conflicts { keyboard.conflicts = conflicts }
    }

    func navigation(_ enabled: Bool, refresh: Bool = false) {
        desktopNavigation = enabled
        updateNavigation(refresh: refresh)
    }

    private func updateNavigation(refresh: Bool = false) {
        let enabled = scratchpadNavigation ?? desktopNavigation
        if !enabled {
            arrowFocus.cancel()
            animation.navigation = nil
        }
        guard let failed = hotkeys.updateNavigation(enabled, scratchpad: scratchpadNavigation == true, refresh: refresh, reserved: keyboard.system.reserved,
                                                    resolve: { keyboard.resolved($0) }) else { return }
        if enabled { publishConflicts(failed, for: Shortcut.navigation) }
        if monitor.preferences.unavailable != failed.count { monitor.preferences.unavailable = failed.count }
        let ready = hotkeys.contains(.left) && hotkeys.contains(.right)
        if monitor.preferences.arrows != ready {
            monitor.preferences.arrows = ready
            monitor.schedule()
        }
    }

    func checkSendKeys() -> Int {
        let system = keyboard.system
        guard system.verified && keyboard.supported else { return 0 }
        return hotkeys.checkSendKeys(reserved: system.reserved)
    }

    func checkFloatingKey() -> Bool { register(Shortcut.floating) }
    var registeredCount: Int { hotkeys.count }

    private func syncNavigation(returningTo target: UInt64? = nil) {
        arrowFocus.cancel()
        if target == nil { discovery.cache.removeAll() }
        lastSpace = nil
        let spaces = SpaceInfo.list()
        monitor.preferences.spaces = spaces
        defer { monitor.schedule() }
        guard AXIsProcessTrusted(), let desktop = Desktop.current(),
              let info = spaces.first(where: { $0.id == desktop.id }) else {
            navigation(false)
            hotkeys.unregister(.toggleFloating)
            return
        }
        switch settings.modes[info.key] {
        case .tiling:
            let reuse = target == desktop.id && layouts[desktop.id] != nil
            run(.tile, returningTo: reuse ? desktop.id : nil)
        case .floating:
            if layouts[desktop.id] != nil || journal.entries.contains(where: { $0.space == desktop.id }) {
                run(.restore)
            } else { navigation(false); hotkeys.unregister(.toggleFloating); observe([]) }
        case nil:
            guard journal.entries.filter({ $0.space == desktop.id }).count >= 2 else { return }
            let windows = Window.scan(desktop)
            let minimums = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.minimum) })
            guard let strip = journal.resume(windows.map(\.record), in: desktop.area, minimums: minimums),
                  desktop.isCurrent else { return }
            layouts[desktop.id] = strip
            run(.tile)
        }
    }

    @objc private func processExited(_ notification: Notification) {
        defer { schedule(); scratchpad.refreshShade() }
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let launch = app.launchDate else { return }
        let before = journal
        if journal.removeFloating(pid: app.processIdentifier, launched: launch), !save() { journal = before }
    }

    @objc private func spaceChanged(_ notification: Notification) {
        arrowFocus.cancel()
        scratchpad.refreshShade()
        spaceGeneration &+= 1
        let generation = spaceGeneration
        monitor.syncMenuSpace()
        focusScheduler.cancelAll()
        let entering = notification.name == NSWorkspace.activeSpaceDidChangeNotification
        if entering { Navigator.dismissIfOpen() }
        let began = ProcessInfo.processInfo.systemUptime
        spaceSync?.cancel()
        if !entering || pendingArrow?.generation != generation { pendingArrow = nil }
        warmup?.cancel()
        transitionTarget = nil
        scans.spaceChanged()
        hotkeys.unregister(.toggleFloating)
        monitor.preferences.spaces = SpaceInfo.list()
        layoutWork.cancel()
        let destination = entering ? Desktop.current() : nil
        if pendingArrow?.valid(on: destination?.id, generation: generation, now: began) != true {
            pendingArrow = nil
        }
        if let destination {
            discovery.cache.enter(destination.id)
            prepareNavigation(on: destination)
        } else { discovery.cache.removeAll() }
        animation.cancel()
        if let destination, scratchpadNavigation == nil, destination.id != lastSpace,
           let info = monitor.preferences.spaces.first(where: { $0.id == destination.id }),
           settings.modes[info.key] == .tiling, (layouts[destination.id]?.order.count ?? 2) > 1 {
            transitionTarget = destination.id
            desktopNavigation = false
            hotkeys.beginTransition(reserved: keyboard.system.reserved) { keyboard.resolved($0) }
        } else { navigation(false) }
        lastSpace = nil
        scheduleSpaceSync(generation: generation, began: began, entering: entering,
                          candidate: destination?.id, attempt: 0)
    }

    // A stable Space ID and a focused window on that Space let us resume
    // without waiting for the slowest Mission Control transition.
    private func scheduleSpaceSync(generation: Int, began: TimeInterval, entering: Bool,
                                   candidate: UInt64?, attempt: Int) {
        let delays = [16, 20, 32, 48, 84]
        let work = DispatchWorkItem { [weak self] in
            guard let self, generation == self.spaceGeneration else { return }
            let destination = Desktop.currentID()
            if entering, attempt + 1 < delays.count {
                let ready = destination == candidate && Desktop.current().map { desktop in
                    guard let focused = Window.focusedID() else { return false }
                    return desktop.id == destination && desktop.contains(focused)
                } == true
                if !ready {
                    self.scheduleSpaceSync(generation: generation, began: began, entering: true,
                                           candidate: destination, attempt: attempt + 1)
                    return
                }
            }
            self.spaceSync = nil
            let queued = self.pendingArrow
            self.pendingArrow = nil
            self.syncNavigation(returningTo: entering ? destination : nil)
            guard generation == self.spaceGeneration else { return }
            self.transitionTarget = nil
            self.updateNavigation()
            self.monitor.spaceLayoutReady()
            let now = ProcessInfo.processInfo.systemUptime
            if let queued, self.desktopNavigation, self.scratchpadNavigation == nil,
               queued.valid(on: destination, generation: generation, now: now),
               self.lastSpace == queued.space, Desktop.currentID() == queued.space,
               Self.noClick(since: queued.event), let focused = Window.focusedID(),
               self.lastIDs.contains(focused) {
                self.arrow(queued.command, event: queued.event, received: now)
                return
            }
            if entering, let destination, generation == self.spaceGeneration, Desktop.currentID() == destination {
                self.checkReturnFocus(destination, began: began)
            }
        }
        spaceSync = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(entering ? delays[attempt] : 200), execute: work)
    }

    // WindowServer and AX can settle at different times after Mission Control.
    // Retry briefly if the overlay is still visible or the target isn't ready.
    private func checkReturnFocus(_ space: UInt64, began: TimeInterval) {
        let generation = spaceGeneration
        focusScheduler.recover(.spaceReturn) { [weak self] in
            guard let self, generation == self.spaceGeneration else { return .stop }
            guard !self.movingWindow, let layout = self.layouts[space], !self.animation.isRunning else { return .stop }
            switch FocusRecovery.onReturn(to: space, layout: layout, history: self.spaceFocus) {
            case .stop: return .stop
            case .retry: return .retry
            case .activate(let selected):
                guard generation == self.spaceGeneration, Self.noClick(since: began) else { return .stop }
                self.activateWindow(selected, reason: "spaceReturn")
                return .stop
            }
        }
    }

    private func watchFocus(_ window: Window?) {
        focusWatch.watch(window?.record, state: { [weak self] record in
            guard let self, lastSpace == record.space, lastIDs.first == record.id,
                  !movingWindow, spaceSync == nil else { return .stop }
            return animation.isRunning ? .wait : .check
        }, rescan: { [weak self] fading in
            self?.discovery.cache.invalidate()
            self?.run(nil, fading: fading)
        })
    }

    // After closing its last window an app can stay active with no key window.
    // Only hand off focus if the same app (or an empty Finder desktop) still owns it.
    private func recoverAfterClose(_ closed: SavedWindow, target: Window, began: TimeInterval) {
        focusScheduler.recover(.windowClosed) { [weak self] in
            guard let self, !self.movingWindow, self.spaceSync == nil,
                  self.lastSpace == closed.space,
                  self.lastIDs.first == target.id || self.lastIDs.first == closed.id else { return .stop }
            switch FocusRecovery.afterClose(closed, target: target, began: began) {
            case .stop: return .stop
            case .retry: return .retry
            case .activate: break
            }
            self.activateWindow(target, reason: "closeRecovery")
            if Window.focusedID() == target.id {
                self.spaceFocus.remember(target.record)
                self.navigation(self.lastIDs.count > 1)
            }
            // Reconcile once more after any in-flight resize, even when activation was asynchronous.
            self.enqueue(after: 320)
            return .stop
        }
    }

    @objc private func applicationActivated(_ note: Notification) {
        if let destination = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            scratchpad.applicationActivated(destination)
            if scratchpad.activeMember(destination) != nil {
                // Shared scratchpad windows never join the desktop strip.
                focusScheduler.cancelFirstWindow()
                focusScheduler.cancelChange()
                return
            }
        }
        // The active-Space observer handles real switches. An expected
        // activation on this strip needs no Space list or delayed retries.
        let expected = animation.navigation?.destination.pid
        if expected == nil || expected != (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier {
            monitor.syncMenuSpace()
        }
        focusScheduler.cancelFirstWindow()
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.activationPolicy == .regular, !managedOwners.contains(app.processIdentifier),
              let space = lastSpace, Desktop.currentID() == space, layouts[space] != nil,
              AXIsProcessTrusted() else { focusChanged(); return }
        // Launch can precede the first AX window. Listen for its creation even if
        // the first scan finds nothing, instead of waiting for a later focus change.
        windowObservers.update(owners: managedOwners.union([app.processIdentifier]))
        focusChanged(after: 0)
        checkFirstWindow(app, space: space)
    }

    // A process can activate before registering its AX observer or even before creating
    // a window. Only poll the focused ID briefly, and stop as soon as it joins the strip.
    private func checkFirstWindow(_ app: NSRunningApplication, space: UInt64) {
        focusScheduler.awaitFirstWindow { [weak self] in
            guard let self, app.isActive, !app.isTerminated, self.lastSpace == space,
                  self.layouts[space] != nil, Desktop.currentID() == space, AXIsProcessTrusted() else { return .stop }
            if let id = Window.focusedID() {
                if self.lastIDs.contains(id) || self.monitor.exception(space, id) { return .stop }
                self.run(nil)
                if self.lastIDs.contains(id) { return .stop }
            }
            return .retry
        }
    }

    private func focusChanged(after delay: Int = 24) {
        focusScheduler.changed(after: delay, hasLayouts: !layouts.isEmpty) { [weak self] in
            guard let self else { return }
            if animation.navigation != nil {
                focusChanged(after: 48)
                return
            }
            if focusScheduler.confirmed(now: ProcessInfo.processInfo.systemUptime,
                                        sameSpace: lastSpace == Desktop.currentID(), focused: Window.focusedID()) {
                Performance.shared.confirmations += 1
            } else {
                run(nil)
            }
        }
    }

    @objc private func schedule() {
        animation.invalidateValidation()
        discovery.cache.invalidate()
        enqueue(after: 65)
    }

    private func enqueue(after milliseconds: Int) {
        guard !layouts.isEmpty else { layoutWork.cancel(); return }
        layoutWork.schedule(after: .milliseconds(milliseconds)) { [weak self] in self?.run(nil) }
    }

    private func observe(_ windows: [Window], floating: [Window] = []) {
        managedOwners = Set(windows.map { $0.record.pid })
        let watched = floating.filter { window in
            Window.rules.contains { $0.scope == .title && $0.bundle == window.app.bundleIdentifier?.lowercased() }
        }
        managedOwners.formUnion(watched.map { $0.record.pid })
        windowObservers.update(owners: managedOwners)
    }

    private func handleWindowEvent(_ event: WindowObserverRegistry.Event) {
        switch event {
        case .focusChanged(let owner):
            // Skip the navigation debounce for the first window of an app.
            let opening = owner.map { !managedOwners.contains($0) } ?? false
            focusChanged(after: opening ? 0 : 24)
        case let .titleChanged(owner, element):
            if monitor.tabs.titleChanged(owner: owner, element: element) { monitor.schedule() }
            if Window.rules.contains(where: { $0.scope == .title }) { schedule() }
        case .created:
            animation.invalidateValidation()
            discovery.cache.invalidate()
            enqueue(after: 0)
        case .visibilityChanged:
            schedule()
        }
    }

    private func save() -> Bool {
        do {
            try journalStore.save(journal)
            return true
        } catch { NSSound.beep(); return false }
    }

    private func restore(_ desktop: Desktop, _ windows: [Window]) {
        focusScheduler.cancelRecovery()
        spaceFocus.clear(desktop.id)
        scans.resetObservation()
        snapshot(desktop.id)
        hotkeys.unregister(.toggleFloating)
        discovery.cache.invalidate()
        focusScheduler.cancelChange()
        animation.cancel()
        navigation(false)
        monitor.tabs.clear()
        diagramFrames[desktop.id] = nil
        layouts[desktop.id] = nil
        lastSpace = nil
        observe([])
        for w in windows {
            guard let frame = journal.original(for: w.record) else { continue }
            if w.place(frame, on: desktop) { journal.forget(w.record) } else { NSSound.beep() }
        }
        _ = save()
    }

    private func run(_ command: Command?, retry: Int = 0, eventTime: Double? = nil,
                     fading: UInt32? = nil, floatingTarget: SavedWindow? = nil, returningTo: UInt64? = nil,
                     arrowDesktop: Desktop? = nil) {
        // AX discovery competes with the display link on activation. Defer
        // routine reconciliation only, never keyboard commands or close recovery.
        if command == nil, fading == nil, scratchpad.animating || animation.navigation != nil {
            enqueue(after: 32)
            return
        }
        if command != nil && eventTime == nil {
            arrowFocus.cancel()
            animation.navigation = nil
        }
        if let command, let request = Scratchpad.request(for: command) {
            do { _ = try ActionPort.scratchpad?(request, nil) } catch { NSSound.beep() }
            return
        }
        if command == .navigator { Navigator.shared.toggle(); return }
        if command == .settings {
            monitor.togglePanel()
            return
        }
        if command == .quit { quit(); return }
        guard !movingWindow, command != nil || spaceSync == nil else { return }
        defer { if command != nil { monitor.schedule(after: 0.12) } }
        guard AXIsProcessTrusted(), let desktop = arrowDesktop ?? Desktop.current() else {
            navigation(false)
            if command != nil { NSSound.beep() }
            return
        }
        if eventTime != nil && lastSpace != desktop.id { return }
        if command == .toggleLayout {
            run(layouts[desktop.id] == nil ? .tile : .restore)
            return
        }
        if command == .tile || command == .restore {
            guard let info = SpaceInfo.list().first(where: { $0.id == desktop.id }) else { return }
            let mode: LayoutMode = command == .tile ? .tiling : .floating
            if settings.modes[info.key] != mode && !write({ $0.modes[info.key] = mode }) { return }
            if command == .tile { _ = register(Shortcut.floating) }
        }
        if command != .tile && command != .restore && layouts[desktop.id] == nil {
            navigation(false)
            lastSpace = nil
            observe([])
            return
        }
        if command == nil {
            if dividers.dragging || NSEvent.pressedMouseButtons != 0 { enqueue(after: 24); return }
            if animation.isRunning && Window.focusedID() == (animation.handoff?.source.id ?? lastIDs.first) {
                // A second window may have opened or closed without moving the focus.
                if discovery.cache.isEmpty { enqueue(after: 80) }
                return
            }
        }
        let arrow = eventTime != nil
        let stats = Performance.shared
        stats.measure(.drain, enabled: arrow) { animation.drain() }
        if command == .restore { layoutWork.cancel(); restore(desktop, Window.scan(desktop, restoring: journal)); return }
        let reuse = returningTo == desktop.id
        if reuse && desktop.id != transitionTarget { discovery.cache.enter(desktop.id) }
        guard var inventory = discovery.discover(on: desktop, navigating: arrow, fading: fading, stats: stats, returning: reuse) else { return }
        let floating = inventory.floating
        let pending = inventory.pending
        let fromCache = inventory.fromCache
        var released = false
        for w in floating {
            guard let original = journal.original(for: w.record),
                  attribute(w.ax, kAXModalAttribute) as? Bool != true,
                  attribute(w.ax, kAXRoleAttribute) as? String == kAXWindowRole else { continue }
            if w.place(original, on: desktop) {
                journal.forget(w.record)
                released = true
            }
        }
        if released { _ = save() }
        if command == .toggleFloating {
            guard let focused = floatingTarget?.id ?? Window.focusedID(),
                  let w = inventory.windows.first(where: { $0.id == focused }),
                  let controller = FloatingController(current: w.record, requested: floatingTarget),
                  let layout = layouts[desktop.id], desktop.isCurrent else { return }
            animation.cancel()
            discovery.cache.invalidate()
            do {
                let change = try controller.toggle(in: layout, live: inventory.windows.map(\.record), journal: journal,
                                                   save: journalStore.save, place: { w.place($0, on: desktop) })
                journal = change.journal
                if let next = change.reattachedLayout { layouts[desktop.id] = next }
            } catch {
                NSSound.beep()
                return
            }
            run(.tile)
            return
        }
        inventory.windows.removeAll { w in journal.exceptions?.contains { $0.matches(w.record) } == true }
        let windows = inventory.windows
        if !fromCache {
            let space = desktop.id
            let live = windows.map(\.record)
            let settled = lastSpace == space && !pending && spaceSync == nil
            let waiting = scans.shouldWait(space: space, layout: layouts[space], journal: journal, live: live,
                                           floating: floating.map(\.id), sameDesktop: settled, command: command) { [weak self] action in
                switch action {
                case .syncNavigation: self?.syncNavigation()
                case .reconcile: self?.run(nil)
                }
            }
            if waiting {
                // Focus can return before it is safe to prune the saved layout.
                if command == nil, settled,
                   let closed = spaceFocus.closedFocus(in: space, previous: lastIDs.first, live: live),
                   Set(lastIDs).subtracting(live.map(\.id)) == [closed.id],
                   let preferred = spaceFocus.preferred(in: space, live: live),
                   let target = windows.first(where: { $0.id == preferred.id }) {
                    recoverAfterClose(closed, target: target, began: ProcessInfo.processInfo.systemUptime)
                }
                return
            }
        }
        if (command == .tile || released) && windows.isEmpty && (!pending || retry >= ScanCoordinator.retryLimit) {
            monitor.tabs.clear()
            dividers.stop()
            layouts[desktop.id] = Strip()
            diagramFrames[desktop.id] = nil
            lastIDs = []
            observe([], floating: floating)
            navigation(false)
        }
        scans.retryIfPending(pending, command: command, attempt: retry, on: layoutWork) { [weak self] attempt in
            guard let self, desktop.isCurrent else { return }
            if self.layouts[desktop.id] == nil && command == .tile {
                self.run(.tile, retry: attempt)
            } else { self.run(nil) }
        }
        // Wait for AX to report the rest of a saved stack before pruning it.
        if pending && retry < ScanCoordinator.retryLimit && command == .tile && layouts[desktop.id] == nil
            && journal.snapshots?[desktop.id] != nil { return }
        let ids = windows.map(\.id)
        guard !ids.isEmpty else { navigation(false); return }
        let focused = stats.measure(.focusRead, enabled: arrow) { Window.focusedID() }
        let returning = layouts[desktop.id] == nil
        let previous = !returning && lastSpace == desktop.id ? lastIDs : nil
        guard let selection = FocusSelection(space: desktop.id, command: command, focused: focused, ids: ids,
                                             previous: previous, history: spaceFocus, live: windows.map(\.record)) else {
            navigation(false)
            return
        }
        let eligible = selection.managed != nil
        let reflow = selection.reflow
        var front = selection.anchor
        if let pending = animation.handoff {
            if let logical = selection.handoffTarget(from: pending.source, to: pending.destination.record,
                                                      isLive: { target in windows.contains { $0.record.matches(target) } },
                                                      noClick: Self.noClick(since: pending.began)) {
                front = logical
            } else {
                animation.handoff = nil
            }
        }
        var expected: UInt32?
        if arrow, let flight = animation.navigation, let actual = selection.managed,
           var strip = layouts[desktop.id],
           let anchor = flight.anchor(focused: actual, space: desktop.id, current: strip.current,
                                      live: { record in windows.contains { $0.record.matches(record) } },
                                      noClick: Self.noClick(since: flight.began)),
           let command {
            guard let next = strip.navigate(command, from: anchor) else { return }
            front = anchor
            expected = next
        }
        if !returning { navigation(eligible && ids.count > 1) }
        if command == nil {
            if lastSpace == desktop.id && ids == lastIDs && lastIDs.first == front {
                if !pending, let frames = diagramFrames[desktop.id], Set(frames.keys) == Set(ids) {
                    discovery.cache.store(on: desktop, windows: windows, frames: frames, complete: true)
                }
                return
            }
        }
        let planner = LayoutPlanner(space: desktop.id, area: desktop.area, gaps: settings.gaps,
                                    layout: layouts[desktop.id], journal: journal)
        let plan = planner.plan(command: command, from: front, expected: expected,
                                newArrival: reflow && eligible && !lastIDs.contains(front),
                                cachedFrames: discovery.cache.frames, live: windows.map(\.record),
                                initialWidths: Dictionary(uniqueKeysWithValues: windows.compactMap { window in
                                    window.initialWidth.map { (window.id, $0) }
                                }), minimums: Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.minimum) })) { strip, records in
            scans.reinsert(in: &strip, space: desktop.id, live: records, now: ProcessInfo.processInfo.systemUptime)
        }
        guard let plan else {
            if command == .toggleTabs { NSSound.beep() }
            return
        }
        guard let commit = LayoutCommit(plan: plan, inventory: inventory, id: { $0.id }),
              desktop.isCurrent else { return }
        if returning { navigation(eligible && ids.count > 1) }
        let arrivals = reflow ? Set(ids).subtracting(lastIDs) : []
        do {
            try commit.apply(journal: journal, record: { $0.record }, save: journalStore.save) { updated in
                journal = updated
                publish(commit, on: desktop, ids: ids)
            } present: {
                present(commit, on: desktop, ids: ids, selection: selection, arrivals: arrivals,
                        command: command, eventTime: eventTime)
            }
        } catch {
            NSSound.beep()
            navigation(false)
        }
    }

    private func publish(_ commit: LayoutCommit<Window>, on desktop: Desktop, ids: [UInt32]) {
        let plan = commit.plan
        let inventory = commit.inventory
        discovery.cache.store(on: desktop, windows: inventory.windows, frames: plan.frames, complete: commit.cacheable)
        layouts[desktop.id] = plan.strip
        diagramFrames[desktop.id] = plan.frames
        snapshotWork.schedule(after: .milliseconds(800)) { [weak self] in self?.flushLayouts() }
        let changedSpace = lastSpace != desktop.id
        lastSpace = desktop.id
        dividers.configure(plan.strip, desktop: desktop, box: settings.gaps.box(desktop.area),
                           windows: commit.participants, frames: plan.frames)
        lastIDs = [plan.focus] + ids.filter { $0 != plan.focus }
        if changedSpace || !inventory.fromCache { observe(inventory.windows, floating: inventory.floating) }
        watchFocus(ids.count > 1 ? commit.selected : nil)
    }

    private func present(_ commit: LayoutCommit<Window>, on desktop: Desktop, ids: [UInt32],
                         selection: FocusSelection, arrivals: Set<UInt32>, command: Command?, eventTime: Double?) {
        let plan = commit.plan
        let focus = plan.focus
        let participants = commit.participants
        let selected = commit.selected
        let reflow = selection.reflow
        let arrow = eventTime != nil
        let stats = Performance.shared
        let travel = plan.travel
        let animate = command != .tile && (reflow || travel != 0 || animation.isRunning)
        let config = monitor.preferences
        let redirecting = arrow && animation.navigation != nil
        arrowFocus.cancel()
        animation.apply(participants, frames: plan.frames, desktop: desktop, travel: travel, reflow: reflow, arrivals: arrivals,
                        opening: plan.opening, style: animate ? config.motionStyle : .instant, speed: config.motionSpeed, mode: config.writeMode,
                        eventTime: eventTime)
        if let eventTime, animation.isRunning, let actual = selection.managed,
           let source = participants.first(where: { $0.id == actual }) {
            animation.navigation = NavigationFlight(source: source.record, destination: selected.record,
                                                    began: eventTime)
        }
        if animation.isRunning, !reflow {
            if arrow && config.writeMode == .async {
                pendingMenu = (desktop, focus)
            } else {
                monitor.scrollMenu(desktop, focus: focus, timing: animation.timing)
            }
        }
        // Mail can spend hundreds of milliseconds resigning key status. Its
        // synchronous AX position writes must finish before deactivation.
        if let actual = selection.managed, command != nil, command != .tile, focus != actual, animation.isRunning,
           let source = commit.inventory.windows.first(where: { $0.id == actual }),
           source.app.bundleIdentifier?.lowercased() == "com.apple.mail",
           source.record.pid != selected.record.pid {
            animation.handoff = .init(source: source.record, destination: selected,
                                      began: eventTime ?? ProcessInfo.processInfo.systemUptime)
        } else if selection.managed != nil || plan.recalledFocus == selected.id {
            spaceFocus.remember(selected.record)
        }
        stats.measure(.tabPreparation, enabled: arrow) {
            monitor.tabs.prepare(plan.strip, windows: participants, refreshTitles: !commit.inventory.fromCache)
        }
        monitor.schedule()
        if let closed = selection.closed {
            recoverAfterClose(closed, target: selected, began: ProcessInfo.processInfo.systemUptime)
        }
        guard let actual = selection.managed, desktop.isCurrent else { return }
        // Restore the stacking order of other tab groups before raising the focused window.
        // AXRaise does not require activating the background application.
        if command == .tile {
            for group in plan.strip.tabGroups where !group.ids.contains(focus) {
                guard Desktop.currentID() == desktop.id, desktop.contains(group.selected) else { return }
                guard ids.first(where: group.ids.contains) != group.selected,
                      let top = participants.first(where: { $0.id == group.selected }),
                      group.ids.allSatisfy({ plan.frames[$0] == plan.frames[group.selected] }) else { continue }
                applyFocus(top, activate: false, reason: "restoreTabs")
            }
        }
        if command == nil && ids.first == focus { return }
        guard animation.handoff == nil else { return }
        let reason = command.map { String(describing: $0) } ?? "reconcile"
        if let eventTime, animation.isRunning {
            let sourcePID = animation.navigation?.source.pid
            // A deferred focus request must not steal focus after an app switch.
            arrowFocus.submit(selected, activate: focus != actual || redirecting, reason: reason) { [weak self] in
                guard let self, !movingWindow, spaceSync == nil, lastSpace == desktop.id,
                      layouts[desktop.id]?.current == focus, Self.noClick(since: eventTime),
                      desktop.isCurrent, desktop.contains(focus),
                      !selected.app.isTerminated, !selected.app.isHidden else { return false }
                if let sourcePID, let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                   front != sourcePID && front != selected.record.pid { return false }
                return true
            } willActivate: { [weak self] in
                self?.focusScheduler.expect(focus, now: ProcessInfo.processInfo.systemUptime)
            }
            return
        }
        stats.measure(.focusApply, enabled: arrow) {
            raise(selected, activate: command != nil && focus != actual, reason: reason, arrow: arrow)
        }
    }

    private static func noClick(since began: TimeInterval) -> Bool {
        let elapsed = ProcessInfo.processInfo.systemUptime - began
        return NSEvent.pressedMouseButtons == 0 &&
            [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown].allSatisfy {
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) > elapsed
            }
    }

    private func completeHandoff(_ pending: ScrollAnimation.Handoff) {
        let target = pending.destination
        guard let desktop = Desktop.current(), desktop.id == pending.source.space,
              !movingWindow, spaceSync == nil, layouts[desktop.id]?.current == target.id,
              !target.app.isTerminated, !target.app.isHidden, desktop.contains(target.id),
              Window.focusedID() == pending.source.id, Self.noClick(since: pending.began),
              Window.visibleIDs()?.contains(target.id) == true else {
            schedule()
            return
        }
        spaceFocus.remember(target.record)
        raise(target, activate: true, reason: "handoff")
        monitor.schedule()
    }

    private func raise(_ selected: Window, activate: Bool, reason: String, arrow: Bool = false) {
        if activate { focusScheduler.expect(selected.id, now: ProcessInfo.processInfo.systemUptime) }
        applyFocus(selected, activate: activate, reason: reason, arrow: arrow)
    }

    private func applyFocus(_ selected: Window, activate: Bool, reason: String, arrow: Bool = false) {
        let trace = ZOrderTrace.shared
        let stats = Performance.shared
        if activate {
            if !selected.app.isActive {
                trace.perform(selected, "activate", reason) { selected.app.activate() }
            }
            stats.measure(.focusMain, enabled: arrow) {
                trace.perform(selected, "AXMain", reason) {
                    AXUIElementSetAttributeValue(selected.ax, kAXMainAttribute as CFString, kCFBooleanTrue) == .success
                }
            }
            stats.measure(.focusWrite, enabled: arrow) {
                trace.perform(selected, "AXFocusedWindow", reason) {
                    AXUIElementSetAttributeValue(AXUIElementCreateApplication(selected.record.pid),
                                                 kAXFocusedWindowAttribute as CFString, selected.ax) == .success
                }
            }
        }
        stats.measure(.focusRaise, enabled: arrow) {
            trace.perform(selected, "AXRaise", reason) {
                AXUIElementPerformAction(selected.ax, kAXRaiseAction as CFString) == .success
            }
        }
    }

    private func focusFromMenu(_ item: SavedWindow) {
        guard !movingWindow, AXIsProcessTrusted(), let desktop = Desktop.current(), desktop.id == item.space,
              let selected = Window.scan(desktop).first(where: { $0.record.matches(item) }),
              Desktop.currentID() == desktop.id, desktop.contains(item.id) else { NSSound.beep(); return }
        activateWindow(selected, reason: "menu")
    }

    private func activateWindow(_ selected: Window, reason: String) {
        arrowFocus.cancel()
        animation.navigation = nil
        animation.handoff = nil
        focusScheduler.cancelChange()
        applyFocus(selected, activate: true, reason: reason)
        focusChanged()
        monitor.schedule()
    }

    private func quit() {
        animation.drain()
        layoutWork.cancel()
        if AXIsProcessTrusted(), let desktop = Desktop.current(), layouts[desktop.id] != nil {
            restore(desktop, Window.scan(desktop, restoring: journal))
        }
        requestQuit?()
    }
}

extension Manager {
    private func refreshKeyboard(force: Bool) {
        let next = NativeKeys.read()
        guard force || next != keyboard.system else {
            if hotkeys.needsNavigationRetry { updateNavigation(refresh: true) }
            return
        }
        let floatingKey = hotkeys.contains(.toggleFloating) || monitor.preferences.managed
        keyboard.system = next
        let reserved = keyboard.bindings.filter { next.reserved.contains($0.chord) }
        for key in reserved { hotkeys.unregister(key.command) }
        keyboard.conflicts = Set(reserved.map(\.command))
        _ = register(Shortcut.global)
        if hotkeys.navigationEnabled { updateNavigation(refresh: true) }
        if floatingKey { _ = register(Shortcut.floating) }
        updateSendKeys()
    }

    func updateSendKeys() {
        let system = keyboard.system
        let allowed = keyboard.supported && system.verified && AXIsProcessTrusted()
        keyboard.busy = hotkeys.updateSendKeys(enabled: allowed ? keyboard.enabled : [], reserved: system.reserved, bindings: keyboard.bindings)
    }

    private func moveError(_ reason: String) {
        keyboard.message = reason
        NSSound.beep()
    }

    @objc private func testTransfer(_ notification: Notification) {
        guard !movingWindow, !animation.isRunning, spaceSync == nil,
              let probe = MissionTransfer.testRequest(notification) else { return }
        movingWindow = true
        Task { @MainActor in
            _ = await probe.perform(testing: true)
            movingWindow = false
            syncNavigation()
        }
    }

    private func sendWindow(_ target: SpaceTarget) {
        guard !movingWindow else { return }
        let spaces = SpaceInfo.list()
        guard AXIsProcessTrusted(), let desktop = Desktop.current(),
              let destination = target.destination(in: spaces.map(\.id), current: desktop.id),
              let info = spaces.first(where: { $0.id == destination }) else {
            moveError("Elige otro escritorio disponible.")
            return
        }
        guard NSEvent.pressedMouseButtons == 0, let focused = Window.focusedID(),
              let window = Window.scan(desktop).first(where: { $0.id == focused }),
              Desktop.currentID() == desktop.id, desktop.contains(focused),
              Window.focusedID() == focused else {
            moveError("Enfoca una ventana normal de este escritorio.")
            return
        }
        _ = beginMove(window.record, app: window.app, from: desktop, to: info)
    }

    private func beginMove(_ record: SavedWindow, app: NSRunningApplication, from desktop: Desktop,
                           to info: SpaceInfo) -> Bool {
        animation.cancel()
        discovery.cache.invalidate()
        layoutWork.cancel()
        focusScheduler.cancelChange()
        movingWindow = true
        keyboard.message = "Enviando al escritorio \(info.number)…"
        return transfer.request(record, app: app, from: desktop, to: info) { [weak self] outcome in
            guard let self else { return }
            movingWindow = false
            switch outcome {
            case .requestRejected:
                moveError("macOS rechazó el traslado.")
            case .appExited, .destinationUnconfirmed:
                moveError("No se pudo confirmar el destino. Comprueba Mission Control.")
                syncNavigation()
            case .confirmed:
                completeMove(record, from: desktop, to: info)
            }
        }
    }

    private func completeMove(_ record: SavedWindow, from source: Desktop, to destination: SpaceInfo) {
        journal.depart(record, to: destination.id, tiled: settings.modes[destination.key] == .tiling)
        if var strip = layouts[source.id] {
            strip.removeForTransfer(record.id)
            diagramFrames[source.id]?[record.id] = nil
            layouts[source.id] = strip
            snapshot(source.id)
        }
        lastSpace = nil
        _ = save()
        keyboard.message = "Ventana enviada al escritorio \(destination.number)."
        monitor.schedule()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in self?.syncNavigation() }
    }
}

extension Manager {
    private func applyAction(_ request: WindowAction) throws -> ActionReply {
        guard AXIsProcessTrusted() else { throw AgentError("accessibility_required", "Falta Accesibilidad.") }
        guard activity.allowsAction(mousePressed: NSEvent.pressedMouseButtons != 0) else {
            throw AgentError("busy", "Hay un traslado o cambio de escritorio en curso.")
        }
        let spaces = SpaceInfo.list()
        guard let active = Desktop.current(),
              let info = spaces.first(where: { $0.id == request.space }), info.current == request.current else {
            throw AgentError.changed
        }
        let desktop = Desktop(id: info.id, area: active.area)
        let inventory = try Window.inventory(desktop)
        let targets = try request.validatedTargets(in: inventory, on: desktop, activeID: active.id)
        switch request.operation {
        case let .move(id, destination):
            guard destination != info.id, let target = spaces.first(where: { $0.id == destination }),
                  let (app, record) = targets[id] else { throw AgentError.usage }
            guard beginMove(record, app: app, from: desktop, to: target) else {
                throw AgentError("move_rejected", "macOS rechazó el traslado.")
            }
            return ActionReply("requested")
        case let .focus(id):
            guard info.current, let (app, record) = targets[id],
                  let ax = Window.elements(record.pid)[id] else { throw AgentError.windowChanged }
            if let input = request.sessionInput, input != .current() { throw AgentSession.interrupted }
            activateWindow(Window(app: app, ax: ax, record: record), reason: "cli")
            return ActionReply("requested")
        case let .floating(id, desired):
            guard info.current, let strip = layouts[info.id],
                  let record = targets[id]?.1 else { throw AgentError.windowChanged }
            func detached() -> Bool { journal.exceptions?.contains { $0.matches(record) } == true }
            guard detached() || strip.order.contains(id) else { throw AgentError.windowChanged }
            if detached() != desired { run(.toggleFloating, floatingTarget: record) }
            guard detached() == desired else { throw AgentError.windowChanged }
            return ActionReply("applied")
        case let .arrange(edit):
            let planner = ArrangementPlanner(space: info, settings: settings, area: active.area,
                                             layout: layouts[info.id], journal: journal)
            let plan = try planner.plan(edit, targets: targets.values.map { $0.1 },
                                        inventory: inventory.map { ($0.1, $0.0.bundleIdentifier ?? "") })
            let before = journal
            if journal.snapshots == nil { journal.snapshots = [:] }
            journal.snapshots?[info.id] = plan.snapshot
            guard save() else { journal = before; throw AgentError("save_failed", "No se pudo guardar la distribución.") }
            if !info.current {
                layouts[info.id] = nil
                diagramFrames[info.id] = nil
                return ActionReply("saved_for_visit")
            }
            animation.cancel()
            discovery.cache.invalidate()
            layouts[info.id] = plan.layout
            run(.tile)
            guard Desktop.currentID() == info.id, let applied = layouts[info.id],
                  applied.columnInfo == plan.layout.columnInfo else {
                throw AgentError("unconfirmed", "La distribución cambió. Comprueba layout show.")
            }
            return ActionReply("applied")
        }
    }
}
