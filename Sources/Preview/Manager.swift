import AppKit
import Carbon.HIToolbox
import Columns
import SpaceBridge

@MainActor
final class Manager: NSObject, ApplicationRuntime {
    private lazy var monitor = FocusMonitor()
    private var requestQuit: (() -> Void)?

    func showPanel() { monitor.show() }

    private var keyboard: KeyboardModel { monitor.preferences.keyboard }
    private let hotkeys = HotkeyRegistry()
    private var movingWindow = false
    private var watchingKeys: Timer?
    private var focusWatch: Timer?
    private let animation = ScrollAnimation()
    private var steps = NavigationSteps()
    private var cache = NavigationCache<Window>()
    private var focusWork: DispatchWorkItem?
    private var expectedFocus: (id: UInt32, deadline: Double)?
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
    private var retries = 0
    private var scan = SpaceScan()
    private let scanRetry = DeferredWork()
    private var spaceGeneration = 0
    private var spaceSync: DispatchWorkItem?
    private var spaceFocus = SpaceFocus()
    private var returnWork: DispatchWorkItem?
    private var firstWindowWork: DispatchWorkItem?
    private var lastIDs: [UInt32] = []
    private var lastSpace: UInt64?

    private var activity: RuntimeActivity {
        RuntimeActivity(movingWindow: movingWindow, switchingSpace: spaceSync != nil,
                        animating: animation.isRunning, pendingHandoff: animation.handoff != nil,
                        focus: focusWork?.isCancelled == false, layout: layoutWork.isPending,
                        scan: scanRetry.isPending, returnFocus: returnWork?.isCancelled == false)
    }

    func start(onQuit: @escaping () -> Void) throws(StartupError) {
        do { journal = try journalStore.load() }
        catch { throw .journal }
        guard registerKeys() else { throw .hotkeys }
        requestQuit = onQuit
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
        animation.menuProgress = { [weak self] in self?.monitor.menuFocus.scrollProgress($0) }
        animation.stateChanged = { [weak self] moving in self?.monitor.setScrolling(moving) }
        monitor.frames = { [weak self] space in self?.diagramFrames[space] ?? [:] }
        monitor.quickCommand = { [weak self] command in self?.run(command) }
        monitor.jump = { [weak self] item in self?.focusFromMenu(item) }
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
            self?.cache.invalidate()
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
        ActionPort.start(preferences: monitor.preferences) { [weak self] action in
            guard let self else { throw AgentError.changed }
            return try self.applyAction(action)
        }
        PasskeyCapture.shared.start()
        monitor.start()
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
                    guard manager.hotkeys.canSend(target) else { return }
                    manager.sendWindow(target)
                }
                return noErr
            }
            guard hot.signature == HotkeyRegistry.signature, let command = Command(rawValue: hot.id)
            else { return OSStatus(eventNotHandledErr) }
            let received = ProcessInfo.processInfo.systemUptime
            let timestamp = received - max(0, GetCurrentEventTime() - GetEventTime(event))
            MainActor.assumeIsolated {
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

    private func arrow(_ command: Command, event: Double, received: Double) {
        if animation.onArrival != nil, let space = lastSpace, let strip = layouts[space] {
            steps.append(command, event: event, space: space, strip: strip)
            return
        }
        steps = NavigationSteps()
        performArrow(command, event: event, received: received)
    }

    private func performArrow(_ command: Command, event: Double, received: Double,
                              step: NavigationSteps.Step? = nil) {
        run(command, eventTime: event, step: step)
        Performance.shared.record(event: event, received: received)
        animation.startFirstFrame(for: event)
    }

    private func continueNavigation() {
        // A visible neighbor can take focus without starting another slide.
        while let space = lastSpace, let step = steps.next(space: space, focus: layouts[space]?.current) {
            guard spaceSync == nil, !movingWindow, Self.noClick(since: step.event) else { break }
            performArrow(step.command, event: step.event, received: ProcessInfo.processInfo.systemUptime, step: step)
            if animation.isRunning { return }
            guard layouts[space]?.current == step.to else { break }
        }
        steps = NavigationSteps()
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
        if !enabled { animation.onArrival = nil }
        guard let failed = hotkeys.updateNavigation(enabled, refresh: refresh, reserved: keyboard.system.reserved,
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

    private func syncNavigation() {
        cache.invalidate()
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
            run(.tile)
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
        defer { schedule() }
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let launch = app.launchDate else { return }
        let before = journal
        if journal.removeFloating(pid: app.processIdentifier, launched: launch), !save() { journal = before }
    }

    @objc private func spaceChanged(_ notification: Notification) {
        spaceGeneration &+= 1
        let generation = spaceGeneration
        monitor.syncMenuSpace()
        firstWindowWork?.cancel()
        returnWork?.cancel()
        let entering = notification.name == NSWorkspace.activeSpaceDidChangeNotification
        if entering { Navigator.dismissIfOpen() }
        let began = ProcessInfo.processInfo.systemUptime
        spaceSync?.cancel()
        scanRetry.cancel()
        scan.resetObservation()
        retries = 0
        hotkeys.unregister(.toggleFloating)
        monitor.preferences.spaces = SpaceInfo.list()
        layoutWork.cancel()
        focusWork?.cancel()
        focusWork = nil
        expectedFocus = nil
        cache.invalidate()
        animation.cancel()
        navigation(false)
        lastSpace = nil
        let work = DispatchWorkItem { [weak self] in
            guard let self, generation == self.spaceGeneration else { return }
            self.spaceSync = nil
            let destination = Desktop.currentID()
            self.syncNavigation()
            if entering, let destination, generation == self.spaceGeneration, Desktop.currentID() == destination {
                self.checkReturnFocus(destination, began: began)
            }
        }
        spaceSync = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    // WindowServer and AX can settle at different times after Mission Control.
    // Retry briefly if the overlay is still visible or the target isn't ready.
    private func checkReturnFocus(_ space: UInt64, began: TimeInterval, attempt: Int = 0) {
        let generation = spaceGeneration
        let work = DispatchWorkItem { [weak self] in
            guard let self, generation == self.spaceGeneration else { return }
            self.returnWork = nil
            guard !self.movingWindow, AXIsProcessTrusted(),
                  let desktop = Desktop.current(), desktop.id == space,
                  let layout = self.layouts[space], !self.animation.isRunning,
                  NSEvent.pressedMouseButtons == 0 else { return }
            let reading = Window.focusReading()
            var focused: UInt32?
            if case let .window(id) = reading {
                if layout.order.contains(id), desktop.contains(id) { return }
                focused = id
            }
            @MainActor func retry() {
                if attempt < 3 { self.checkReturnFocus(space, began: began, attempt: attempt + 1) }
            }
            guard reading != .unavailable, let visible = Window.visibleIDs() else { retry(); return }
            if let focused, visible.contains(focused) { retry(); return }
            let members = Set(layout.order)
            let windows = Window.scan(desktop).filter { members.contains($0.id) }
            guard Desktop.currentID() == space else { return }
            guard let target = self.spaceFocus.recovery(in: space, live: windows.map(\.record),
                                                       focused: focused, visible: visible),
                  let selected = windows.first(where: { $0.id == target.id }) else { retry(); return }
            guard Window.focusReading() == reading, desktop.contains(target.id), Desktop.currentID() == space,
                  generation == self.spaceGeneration, Self.noClick(since: began) else { return }
            self.activateWindow(selected, reason: "spaceReturn")
        }
        returnWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0.18 : 0.32), execute: work)
    }

    // Some apps retain a closed NSWindow and send no AX destruction notification.
    // Check only the focused window, and rescan only if it disappears.
    private func watchFocus(_ window: Window?) {
        focusWatch?.invalidate()
        focusWatch = nil
        guard let window else { return }
        let record = window.record
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.lastSpace == record.space, self.lastIDs.first == record.id,
                      !self.movingWindow, self.spaceSync == nil else { self?.focusWatch?.invalidate(); return }
                guard !self.animation.isRunning,
                      let owner = NSWorkspace.shared.frontmostApplication,
                      owner.processIdentifier == record.pid || owner.bundleIdentifier == "com.apple.finder",
                      let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, record.id)
                        as? [[String: Any]] else { return }
                let visible = rows.first?["kCGWindowIsOnscreen"] as? Bool == true
                if visible {
                    guard owner.processIdentifier == record.pid, Window.isFading(rows.first),
                          Window.focusReading() == .missing,
                          Window.hasNoWindows(record.pid) else { return }
                }
                guard Desktop.currentID() == record.space else { return }
                if !visible { self.focusWatch?.invalidate() }
                self.cache.invalidate()
                self.run(nil, fading: visible ? record.id : nil)
            }
        }
        timer.tolerance = 0.015
        focusWatch = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    // After closing its last window an app can stay active with no key window.
    // Only hand off focus if the same app (or an empty Finder desktop) still owns it.
    private func recoverAfterClose(_ closed: SavedWindow, target: Window, began: TimeInterval,
                                   attempt: Int = 0) {
        returnWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.returnWork = nil
            guard let self, !self.movingWindow, self.spaceSync == nil,
                  self.lastSpace == closed.space,
                  self.lastIDs.first == target.id || self.lastIDs.first == closed.id,
                  Desktop.currentID() == closed.space, AXIsProcessTrusted(),
                  let owner = NSWorkspace.shared.frontmostApplication,
                  owner.processIdentifier == closed.pid || owner.bundleIdentifier == "com.apple.finder",
                  NSEvent.pressedMouseButtons == 0,
                  CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
                    > ProcessInfo.processInfo.systemUptime - began else { return }
            let reading = Window.focusReading()
            if case let .window(id) = reading, id != closed.id { return }
            guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                    as? [[String: Any]] else { return }
            let visible = Set(rows.compactMap { $0["kCGWindowNumber"] as? UInt32 })
            let ownerHasWindow = rows.contains { row in
                row["kCGWindowOwnerPID"] as? pid_t == owner.processIdentifier
                    && row["kCGWindowLayer"] as? Int == 0
            }
            // A closed NSWindow can remain visible during AppKit's fade.
            // Never infer closure from transparency alone.
            let fading = rows.first { $0["kCGWindowNumber"] as? UInt32 == closed.id }
            let relinquished = owner.processIdentifier == closed.pid && reading == .missing
                && Window.isFading(fading) && !rows.contains {
                    $0["kCGWindowOwnerPID"] as? pid_t == closed.pid
                        && $0["kCGWindowLayer"] as? Int == 0
                        && $0["kCGWindowNumber"] as? UInt32 != closed.id
                } && Window.hasNoWindows(closed.pid)
            guard (reading != .unavailable || !ownerHasWindow),
                  !visible.contains(closed.id) || relinquished, visible.contains(target.id) else {
                if attempt < 3 {
                    self.recoverAfterClose(closed, target: target, began: began, attempt: attempt + 1)
                }
                return
            }
            guard let desktop = Desktop.current(), desktop.id == closed.space,
                  desktop.contains(target.id), !target.app.isTerminated, !target.app.isHidden,
                  Window.focusReading() == reading, NSWorkspace.shared.frontmostApplication == owner else { return }
            self.activateWindow(target, reason: "closeRecovery")
            if Window.focusedID() == target.id {
                self.spaceFocus.remember(target.record)
                self.navigation(self.lastIDs.count > 1)
            }
            // Reconcile once more after any in-flight resize, even when activation was asynchronous.
            self.enqueue(after: 320)
        }
        returnWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0 : 0.09), execute: work)
    }

    @objc private func applicationActivated(_ note: Notification) {
        monitor.syncMenuSpace()
        firstWindowWork?.cancel()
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
    private func checkFirstWindow(_ app: NSRunningApplication, space: UInt64, attempt: Int = 0) {
        let delays = [32, 32, 32, 40, 40, 48, 48, 48, 48, 48, 48, 60, 90, 140, 220, 280]
        guard attempt < delays.count else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, app.isActive, !app.isTerminated, self.lastSpace == space,
                  self.layouts[space] != nil, Desktop.currentID() == space, AXIsProcessTrusted() else { return }
            if let id = Window.focusedID() {
                if self.lastIDs.contains(id) || self.monitor.exception(space, id) { return }
                self.run(nil)
                if self.lastIDs.contains(id) { return }
            }
            self.checkFirstWindow(app, space: space, attempt: attempt + 1)
        }
        firstWindowWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delays[attempt]), execute: work)
    }

    private func focusChanged(after delay: Int = 24) {
        focusWork?.cancel()
        focusWork = nil
        guard !layouts.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.focusWork = nil
            if let expected = self.expectedFocus, ProcessInfo.processInfo.systemUptime < expected.deadline,
               self.lastSpace == Desktop.currentID(), Window.focusedID() == expected.id {
                Performance.shared.confirmations += 1
                self.expectedFocus = nil
                return
            }
            self.expectedFocus = nil
            self.run(nil)
        }
        focusWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay), execute: work)
    }

    @objc private func schedule() {
        cache.invalidate()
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
            cache.invalidate()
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
        returnWork?.cancel()
        spaceFocus.clear(desktop.id)
        scanRetry.cancel()
        scan.resetObservation()
        snapshot(desktop.id)
        hotkeys.unregister(.toggleFloating)
        cache.invalidate()
        expectedFocus = nil
        focusWork?.cancel()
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

    private func run(_ command: Command?, retry: Int = 0, eventTime: Double? = nil, step: NavigationSteps.Step? = nil,
                     fading: UInt32? = nil, floatingTarget: SavedWindow? = nil) {
        if command != nil && eventTime == nil { animation.onArrival = nil }
        if command == .navigator { Navigator.shared.toggle(); return }
        if command == .settings {
            monitor.togglePanel()
            return
        }
        if command == .quit { quit(); return }
        guard !movingWindow, command != nil || spaceSync == nil else { return }
        defer { if command != nil { monitor.schedule(after: 0.12) } }
        guard AXIsProcessTrusted(), let desktop = Desktop.current() else {
            navigation(false)
            if command != nil { NSSound.beep() }
            return
        }
        if let step, step.space != desktop.id { return }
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
            if NSEvent.pressedMouseButtons != 0 { enqueue(after: 24); return }
            if animation.isRunning && Window.focusedID() == (animation.handoff?.source.id ?? lastIDs.first) {
                // A second window may have opened or closed without moving the focus.
                if cache.isEmpty { enqueue(after: 80) }
                return
            }
        }
        let arrow = eventTime != nil
        let stats = Performance.shared
        stats.measure(.drain, enabled: arrow) { animation.drain() }
        if command == .restore { layoutWork.cancel(); restore(desktop, Window.scan(desktop, restoring: journal)); return }
        var pending = false
        let cached = cache.lookup(on: desktop, navigating: arrow) { windows, desktop in
            stats.measure(.cacheRefresh) { Window.refreshNavigation(windows, on: desktop) }
        }
        var floating: [Window] = []
        var windows: [Window]
        if let cached {
            windows = cached
            stats.hits += 1
        } else {
            windows = stats.measure(.scan, enabled: arrow) {
                Window.scan(desktop, fading: fading, onFloating: { floating.append($0) }, pending: { pending = true })
            }
            if arrow { stats.scans += 1 }
        }
        // The Space may have changed while waiting for AX responses.
        guard cached != nil || Desktop.currentID() == desktop.id else { return }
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
                  let w = windows.first(where: { $0.id == focused }),
                  floatingTarget.map({ $0.matches(w.record) }) ?? true,
                  let layout = layouts[desktop.id], desktop.isCurrent else { return }
            animation.cancel()
            cache.invalidate()
            let saved = journal
            let live = windows.map(\.record)
            if journal.exceptions?.contains(where: { $0.matches(w.record) }) == true {
                let next = journal.reattach(w.record, to: layout, live: live)
                journal.remember(w.record)
                journal.capture(next, in: desktop.id)
                guard save() else { journal = saved; return }
                layouts[desktop.id] = next
            } else {
                let original = journal.original(for: w.record)
                journal.detach(w.record, from: layout, live: live)
                guard save() else { journal = saved; return }
                if let original, !w.place(original, on: desktop) {
                    journal = saved
                    _ = save()
                    NSSound.beep()
                    return
                }
            }
            run(.tile)
            return
        }
        windows.removeAll { w in journal.exceptions?.contains { $0.matches(w.record) } == true }
        if cached == nil {
            let space = desktop.id
            let reference = layouts[space].map {
                LayoutSnapshot($0, members: journal.entries.filter { $0.space == space })
            } ?? journal.snapshots?[space]
            let exceptions = Set((journal.exceptions ?? []).filter { $0.space == space }.map(\.id))
                .union(floating.map(\.id))
            scanRetry.cancel()
            let waiting = scan.shouldWait(space: space, reference: reference, live: windows.map(\.record),
                                          excluding: exceptions, now: ProcessInfo.processInfo.systemUptime,
                                          sameDesktop: lastSpace == space && !pending && spaceSync == nil) {
                Window.visibleIDs(includingOffscreen: true)
            }
            if waiting || scan.needsFollowUp {
                // Check once more after a confirmed absence: a late AX window may not send a creation event.
                scanRetry.schedule(after: .milliseconds(waiting ? 210 : 1500)) { [weak self] in
                    guard let self, Desktop.currentID() == space else { return }
                    if waiting && command != nil { self.syncNavigation() }
                    else { self.run(nil) }
                }
                if waiting {
                    // Focus can return before it is safe to prune the saved layout.
                    let live = windows.map(\.record)
                    if command == nil, !pending, lastSpace == space, spaceSync == nil,
                       let closed = spaceFocus.closedFocus(in: space, previous: lastIDs.first, live: live),
                       Set(lastIDs).subtracting(live.map(\.id)) == [closed.id],
                       let preferred = spaceFocus.preferred(in: space, live: live),
                       let target = windows.first(where: { $0.id == preferred.id }) {
                        recoverAfterClose(closed, target: target, began: ProcessInfo.processInfo.systemUptime)
                    }
                    return
                }
            }
        }
        if (command == .tile || released) && windows.isEmpty && (!pending || retry >= 3) {
            monitor.tabs.clear()
            layouts[desktop.id] = Strip()
            diagramFrames[desktop.id] = nil
            lastIDs = []
            observe([], floating: floating)
            navigation(false)
        }
        if command != nil || !pending { retries = retry }
        if pending && retries < 3 {
            retries += 1
            let retry = retries
            layoutWork.schedule(after: .milliseconds(400)) { [weak self] in
                guard let self, desktop.isCurrent else { return }
                if self.layouts[desktop.id] == nil && command == .tile {
                    self.run(.tile, retry: retry)
                } else { self.run(nil) }
            }
        }
        // Wait for AX to report the rest of a saved stack before pruning it.
        if pending && retry < 3 && command == .tile && layouts[desktop.id] == nil
            && journal.snapshots?[desktop.id] != nil { return }
        let ids = windows.map(\.id)
        guard let first = ids.first else { navigation(false); return }
        let focused = stats.measure(.focusRead, enabled: arrow) { Window.focusedID() }
        if let step, focused != step.from { return }
        let eligible = focused.map { ids.contains($0) } ?? false
        let reflow = command == nil && lastSpace == desktop.id && layouts[desktop.id] != nil
            && Set(lastIDs) != Set(ids)
        let closed = reflow && !eligible
            ? spaceFocus.closedFocus(in: desktop.id, previous: lastIDs.first, live: windows.map(\.record)) : nil
        if !eligible && command != .tile && !reflow {
            navigation(false)
            return
        }
        let actual = focused.flatMap { ids.contains($0) ? $0 : nil }
            ?? spaceFocus.preferred(in: desktop.id, live: windows.map(\.record))?.id ?? first
        // During a slide the keyboard navigates from the logical selection, even
        // though Mail is still the key window until the last frame is written.
        var front = actual
        if let pending = animation.handoff {
            if eligible, actual == pending.source.id, pending.source.space == desktop.id,
               windows.contains(where: { $0.record.matches(pending.destination.record) }),
               Self.noClick(since: pending.began) {
                front = pending.destination.id
            } else {
                animation.handoff = nil
            }
        }
        let returning = layouts[desktop.id] == nil
        if !returning { navigation(eligible && ids.count > 1) }
        if command == nil {
            if lastSpace == desktop.id && ids == lastIDs && lastIDs.first == front { return }
        }
        let widths = cached != nil ? [:] : Dictionary(uniqueKeysWithValues: windows.compactMap { window in
            window.initialWidth.map { (window.id, $0) }
        })
        var recalled = returning ? journal.snapshots?[desktop.id]?.recall(windows.map(\.record), initialWidths: widths) : nil
        if returning && journal.snapshots?[desktop.id] == nil && !journal.entries.isEmpty {
            let sizes = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.minimum) })
            recalled = journal.resume(windows.map(\.record), in: desktop.area, minimums: sizes)
        }
        var strip = layouts[desktop.id] ?? recalled ?? Strip()
        let initial = layouts[desktop.id] == nil
            ? windows.sorted { $0.record.frame.minX < $1.record.frame.minX }.map(\.id) : ids
        var focus = recalled?.current ?? front
        var opening: UInt32?
        if cached == nil {
            scan.reinsert(in: &strip, space: desktop.id, live: windows.map(\.record),
                          now: ProcessInfo.processInfo.systemUptime)
            if reflow, eligible, !lastIDs.contains(focus),
               let arrival = windows.first(where: { $0.id == focus }),
               journal.original(for: arrival.record) == nil {
                if !strip.order.contains(focus) { opening = focus }
                strip.insertOpening(focus, initialWidth: widths[focus])
            }
            strip.update(windows: initial, focused: focus, initialWidths: widths)
        }
        let gaps = settings.gaps
        let area = gaps.container(desktop.area)
        // Arrow-only navigation keeps its existing fast path.
        lazy var minimums = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.minimum) })
        if let command, command != .tile {
            guard let next = strip.navigate(command, from: front, area: area,
                                            minimums: cached == nil ? minimums : [:], gap: gaps.spacing) else {
                if command == .toggleTabs { NSSound.beep() }
                return
            }
            if let step, next != step.to { return }
            focus = next
        }
        let oldOffset = strip.offset
        let frames: [UInt32: CGRect]
        if let prior = cache.frames,
           let shifted = strip.translating(prior, focus: focus, in: area, gap: gaps.spacing) {
            frames = shifted
        } else {
            frames = strip.allFrames(in: area, minimums: minimums, focus: focus, gap: gaps.spacing)
        }
        let participants = windows.filter { frames[$0.id] != nil }
        guard let selected = participants.first(where: { $0.id == focus }),
              desktop.isCurrent else { return }
        if returning { navigation(eligible && ids.count > 1) }
        // Back up every window before moving it, including the incoming and outgoing edges.
        let before = journal
        for w in participants { journal.remember(w.record) }
        if journal.entries != before.entries && !save() {
            journal = before
            navigation(false)
            return
        }
        cache.store(on: desktop, windows: windows, frames: frames,
                    complete: !pending && participants.count == windows.count)
        let arrivals = reflow ? Set(ids).subtracting(lastIDs) : []
        layouts[desktop.id] = strip
        diagramFrames[desktop.id] = frames
        snapshotWork.schedule(after: .milliseconds(800)) { [weak self] in self?.flushLayouts() }
        lastSpace = desktop.id
        lastIDs = [focus] + ids.filter { $0 != focus }
        if cached == nil { observe(windows, floating: floating) }
        watchFocus(ids.count > 1 ? selected : nil)
        let travel = oldOffset - strip.offset
        let animate = command != .tile && (reflow || travel != 0 || animation.isRunning)
        let config = monitor.preferences
        animation.apply(participants, frames: frames, desktop: desktop, travel: travel, reflow: reflow, arrivals: arrivals,
                        opening: opening, style: animate ? config.motionStyle : .instant, speed: config.motionSpeed, mode: config.writeMode,
                        eventTime: eventTime)
        if arrow, animation.isRunning {
            animation.onArrival = { [weak self] in self?.continueNavigation() }
        }
        if animation.isRunning, !reflow {
            stats.measure(.menuUpdate, enabled: arrow) { monitor.scrollMenu(desktop, focus: focus) }
        }
        // Mail can spend hundreds of milliseconds resigning key status. Its
        // synchronous AX position writes must finish before deactivation.
        if eligible, command != nil, command != .tile, focus != actual, animation.isRunning,
           let source = windows.first(where: { $0.id == actual }),
           source.app.bundleIdentifier?.lowercased() == "com.apple.mail",
           source.record.pid != selected.record.pid {
            animation.handoff = .init(source: source.record, destination: selected,
                                      began: eventTime ?? ProcessInfo.processInfo.systemUptime)
        } else if eligible || recalled?.current == selected.id {
            spaceFocus.remember(selected.record)
        }
        stats.measure(.tabPreparation, enabled: arrow) {
            monitor.tabs.prepare(strip, windows: participants, refreshTitles: cached == nil)
        }
        monitor.schedule()
        if let closed {
            recoverAfterClose(closed, target: selected, began: ProcessInfo.processInfo.systemUptime)
        }
        guard eligible, desktop.isCurrent else { return }
        // Restore the stacking order of other tab groups before raising the focused window.
        // AXRaise does not require activating the background application.
        if command == .tile {
            for group in strip.tabGroups where !group.ids.contains(focus) {
                guard Desktop.currentID() == desktop.id, desktop.contains(group.selected) else { return }
                guard ids.first(where: group.ids.contains) != group.selected,
                      let top = participants.first(where: { $0.id == group.selected }),
                      group.ids.allSatisfy({ frames[$0] == frames[group.selected] }) else { continue }
                applyFocus(top, activate: false, reason: "restoreTabs")
            }
        }
        if command == nil && ids.first == focus { return }
        guard animation.handoff == nil else { return }
        stats.measure(.focusApply, enabled: arrow) {
            raise(selected, activate: command != nil && focus != actual, reason: command.map { String(describing: $0) } ?? "reconcile",
                  arrow: arrow)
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
        if activate { expectedFocus = (selected.id, ProcessInfo.processInfo.systemUptime + 0.20) }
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
        animation.onArrival = nil
        animation.handoff = nil
        expectedFocus = nil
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
            if hotkeys.needsNavigationRetry { navigation(true, refresh: true) }
            return
        }
        let floatingKey = hotkeys.contains(.toggleFloating) || monitor.preferences.managed
        keyboard.system = next
        let reserved = keyboard.bindings.filter { next.reserved.contains($0.chord) }
        for key in reserved { hotkeys.unregister(key.command) }
        keyboard.conflicts = Set(reserved.map(\.command))
        _ = register(Shortcut.global)
        if hotkeys.navigationEnabled { navigation(true, refresh: true) }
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
        cache.invalidate()
        layoutWork.cancel()
        focusWork?.cancel()
        expectedFocus = nil
        movingWindow = true
        keyboard.message = "Enviando al escritorio \(info.number)…"
        // Mission Control requires the focused window on the active desktop.
        // Keep the existing ID-based CLI route for other sources.
        if #available(macOS 27, *), Desktop.currentID() == desktop.id, Window.focusedID() == record.id {
            let transfer = MissionTransfer(window: record.id, owner: record.pid, source: desktop,
                                           destination: info, spaces: SpaceInfo.list())
            Task { @MainActor in
                let outcome = await transfer.perform()
                self.confirmMove(record, app: app, from: desktop, to: info, attempt: 0, route: outcome)
            }
            return true
        }
        guard NCRequestMove(record.id, info.id) else {
            movingWindow = false
            Diagnostics.recordMove(source: desktop, destination: info, outcome: "requestRejected", checks: 0)
            moveError("macOS rechazó el traslado.")
            return false
        }
        confirmMove(record, app: app, from: desktop, to: info, attempt: 0)
        return true
    }

    private func confirmMove(_ record: SavedWindow, app: NSRunningApplication, from source: Desktop,
                             to destination: SpaceInfo,
                             attempt: Int, route: String = "bridge") {
        let target = Desktop(id: destination.id, area: source.area)
        guard !app.isTerminated, target.contains(record.id) else {
            if attempt < 12 && !app.isTerminated {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                    self?.confirmMove(record, app: app, from: source, to: destination, attempt: attempt + 1, route: route)
                }
            } else {
                movingWindow = false
                Diagnostics.recordMove(source: source, destination: destination,
                                       outcome: app.isTerminated ? "appExited" : "destinationUnconfirmed",
                                       checks: app.isTerminated ? attempt : attempt + 1, route: route)
                moveError("No se pudo confirmar el destino. Comprueba Mission Control.")
                syncNavigation()
            }
            return
        }
        movingWindow = false
        Diagnostics.recordMove(source: source, destination: destination, outcome: "confirmed", checks: attempt + 1, route: route)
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
            cache.invalidate()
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
