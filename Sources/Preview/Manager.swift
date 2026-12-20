import AppKit
import Carbon.HIToolbox
import Columns
import SpaceBridge

@MainActor
final class Manager: NSObject, NSApplicationDelegate {
    private lazy var monitor = FocusMonitor()
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        monitor.show()
        return false
    }

    private var keyboard: KeyboardModel { monitor.preferences.keyboard }
    private var sendKeys: [SpaceTarget: EventHotKeyRef] = [:]
    private static let sendSignature: UInt32 = 0x4E435350
    private var movingWindow = false
    private var watchingKeys: Timer?
    private var focusWatch: Timer?
    private let animation = ScrollAnimation()
    private var cache: NavigationCache?
    private var focusWork: DispatchWorkItem?
    private var expectedFocus: (id: UInt32, deadline: Double)?
    private var diagramFrames: [UInt64:[UInt32:CGRect]] = [:]
    private var layouts: [UInt64: Strip] = [:]
    private var journal = Journal()
    private var snapshotTimer: DispatchWorkItem?
    private var settings: WorkspaceConfig { monitor.preferences.config }

    private func snapshot(_ id: UInt64) {
        guard let strip = layouts[id], !strip.order.isEmpty else { return }
        journal.capture(strip, in: id)
    }

    private func flushLayouts() {
        snapshotTimer?.cancel()
        for id in layouts.keys { snapshot(id) }
        _ = save()
    }

    func applicationWillTerminate(_ notification: Notification) { animation.cancel(); flushLayouts() }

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

    private let file = URL.applicationSupportDirectory.appendingPathComponent("NativeColumns/frames.json")
    private var keys: [Command: EventHotKeyRef] = [:]
    private var timer: DispatchWorkItem?
    private var managedOwners: Set<pid_t> = []
    private var observers: [pid_t: AXObserver] = [:]
    private var retries = 0
    private var scan = SpaceScan()
    private var scanRetry: DispatchWorkItem?
    private var spaceGeneration = 0
    private var spaceSync: DispatchWorkItem?
    private var spaceFocus = SpaceFocus()
    private var returnWork: DispatchWorkItem?
    private var firstWindowWork: DispatchWorkItem?
    private var lastIDs: [UInt32] = []
    private var lastSpace: UInt64?
    private static let signature: UInt32 = 0x4E434F4C

    func start() {
        if FileManager.default.fileExists(atPath: file.path) {
            do { journal = try JSONDecoder().decode(Journal.self, from: Data(contentsOf: file)) }
            catch { stop("No se pudo leer el respaldo de posiciones."); return }
        }
        guard registerKeys() else { stop("No se pudieron reservar los atajos. Comprueba si otra app los usa."); return }
        keyboard.replace = { [weak self] binding in
            guard let self else { throw AgentError.usage }
            try self.replaceShortcut(binding)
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
            self?.cache = nil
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
        catch { stop("No se pudo leer configuration.json."); return }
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
            return LayoutState(space: id, strip: self.layouts[id], frames: self.diagramFrames[id] ?? [:],
                               animating: self.animation.isRunning,
                               busy: self.movingWindow || self.spaceSync != nil || self.animation.handoff != nil
                                   || self.focusWork?.isCancelled == false || self.timer?.isCancelled == false
                                   || self.scanRetry?.isCancelled == false || self.returnWork?.isCancelled == false,
                               outlineID: self.monitor.outlineID)
        }
        ActionPort.start(preferences: monitor.preferences) { [weak self] action in
            guard let self else { throw AgentError.changed }
            return try self.applyAction(action)
        }
        PasskeyCapture.shared.start()
        monitor.start()
        syncNavigation()
    }

    private func stop(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
        NSApp.terminate(nil)
    }

    func registerKeys() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var hot = EventHotKeyID()
            guard let context, let event,
                  GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hot) == noErr else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<Manager>.fromOpaque(context).takeUnretainedValue()
            if hot.signature == Manager.sendSignature, let target = SpaceTarget(rawValue: Int(hot.id)) {
                MainActor.assumeIsolated {
                    guard manager.sendKeys[target] != nil else { return }
                    manager.sendWindow(target)
                }
                return noErr
            }
            guard hot.signature == Manager.signature, let command = Command(rawValue: hot.id)
            else { return OSStatus(eventNotHandledErr) }
            let received = ProcessInfo.processInfo.systemUptime
            let timestamp = received - max(0, GetCurrentEventTime() - GetEventTime(event))
            MainActor.assumeIsolated {
                if command == .left || command == .right {
                    manager.run(command, eventTime: timestamp)
                    Performance.shared.record(event: timestamp, received: received)
                } else { manager.run(command) }
            }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        guard status == noErr else { return false }
        for binding in Shortcut.global { _ = register([binding]) }
        return true
    }

    // Reserve the new chord before releasing the current one. For contextual
    // shortcuts outside their active scope, only probe availability.
    private func replaceShortcut(_ binding: Shortcut) throws {
        let command = binding.command
        let hot = EventHotKeyID(signature: Self.signature, id: command.rawValue)
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(binding.code), binding.modifiers, hot,
                                  GetApplicationEventTarget(), 0, &ref) == noErr, let ref else {
            throw AgentError("shortcut_conflict", "Otra aplicación usa esta combinación.")
        }
        if let old = keys[command] {
            guard UnregisterEventHotKey(old) == noErr else {
                UnregisterEventHotKey(ref)
                throw AgentError("shortcut_busy", "No se pudo liberar el atajo anterior.")
            }
            keys[command] = ref
        } else {
            UnregisterEventHotKey(ref)
        }
    }

    private func register(_ bindings: [Shortcut]) -> Bool {
        var ok = true
        for base in bindings where keys[base.command] == nil {
            let binding = keyboard.resolved(base)
            var ref: EventHotKeyRef?
            let hot = EventHotKeyID(signature: Self.signature, id: binding.command.rawValue)
            guard !keyboard.system.reserved.contains(binding.chord),
                  RegisterEventHotKey(UInt32(binding.code), binding.modifiers, hot,
                                      GetApplicationEventTarget(), 0, &ref) == noErr, let ref else {
                if !keyboard.conflicts.contains(binding.command) { keyboard.conflicts.insert(binding.command) }
                ok = false
                continue
            }
            keyboard.conflicts.remove(binding.command)
            keys[binding.command] = ref
        }
        return ok
    }

    private func unregister(_ command: Command) {
        if let ref = keys.removeValue(forKey: command) { UnregisterEventHotKey(ref) }
    }

    @discardableResult
    func navigation(_ enabled: Bool) -> Bool {
        defer {
            let unavailable = enabled ? Shortcut.navigation.filter { keys[$0.command] == nil }.count : 0
            if monitor.preferences.unavailable != unavailable { monitor.preferences.unavailable = unavailable }
            let ready = Shortcut.navigation.prefix(2).allSatisfy { keys[$0.command] != nil }
            if monitor.preferences.arrows != ready {
                monitor.preferences.arrows = ready
                monitor.schedule()
            }
        }
        if enabled {
            if keys.count == Command.allCases.count { return true }
            _ = register(Shortcut.navigation)
            return true
        }
        for binding in Shortcut.navigation { unregister(binding.command) }
        return true
    }

    func checkSendKeys() -> Int {
        let system = keyboard.system
        guard system.verified && keyboard.supported else { return 0 }
        var count = 0
        for target in SpaceTarget.allCases where !system.reserved.contains(target.proposed) {
            var ref: EventHotKeyRef?
            let hot = EventHotKeyID(signature:Self.sendSignature,id:UInt32(target.rawValue))
            if RegisterEventHotKey(UInt32(target.proposed.code),target.proposed.modifiers,hot,
                                   GetApplicationEventTarget(),0,&ref) == noErr, let ref {
                UnregisterEventHotKey(ref)
                count += 1
            }
        }
        return count
    }

    func checkFloatingKey() -> Bool { register(Shortcut.floating) }
    var registeredCount: Int { keys.count }

    private func syncNavigation() {
        cache = nil
        lastSpace = nil
        let spaces = SpaceInfo.list()
        monitor.preferences.spaces = spaces
        defer { monitor.schedule() }
        guard AXIsProcessTrusted(), let desktop = Desktop.current(),
              let info = spaces.first(where: { $0.id == desktop.id }) else {
            navigation(false)
            unregister(.toggleFloating)
            return
        }
        switch settings.modes[info.key] {
        case .tiling:
            run(.tile)
        case .floating:
            if layouts[desktop.id] != nil || journal.entries.contains(where: { $0.space == desktop.id }) {
                run(.restore)
            } else { navigation(false); unregister(.toggleFloating); observe([]) }
        case nil:
            guard journal.entries.filter({ $0.space == desktop.id }).count >= 2 else { return }
            let windows = Window.scan(desktop)
            let minimums = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.minimum) })
            guard let strip = journal.resume(windows.map(\.record), in: desktop.area, minimums: minimums),
                  Desktop.current()?.id == desktop.id else { return }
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
        scanRetry?.cancel()
        scan.resetObservation()
        retries = 0
        unregister(.toggleFloating)
        monitor.preferences.spaces = SpaceInfo.list()
        timer?.cancel()
        focusWork?.cancel()
        focusWork = nil
        timer = nil
        expectedFocus = nil
        cache = nil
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
                self.cache = nil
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
        observe(owners: managedOwners.union([app.processIdentifier]))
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
        cache = nil
        enqueue(after: 65)
    }

    private func enqueue(after milliseconds: Int) {
        timer?.cancel()
        guard !layouts.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.timer = nil
            self?.run(nil)
        }
        timer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(milliseconds), execute: work)
    }

    private func observe(_ windows: [Window], floating: [Window] = []) {
        managedOwners = Set(windows.map { $0.record.pid })
        let watched = floating.filter { window in
            Window.rules.contains { $0.scope == .title && $0.bundle == window.app.bundleIdentifier?.lowercased() }
        }
        managedOwners.formUnion(watched.map { $0.record.pid })
        observe(owners: managedOwners)
    }

    private func observe(owners: Set<pid_t>) {
        for pid in Set(observers.keys).subtracting(owners) {
            guard let observer = observers.removeValue(forKey: pid) else { continue }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        for pid in owners where observers[pid] == nil {
            var value: AXObserver?
            guard AXObserverCreate(pid, { _,element,notification,context in
                guard let context else { return }
                let manager = Unmanaged<Manager>.fromOpaque(context).takeUnretainedValue()
                let event = notification as String
                MainActor.assumeIsolated {
                    switch event {
                    case kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification:
                        // Skip the navigation debounce for the first window of an app.
                        var owner: pid_t = 0
                        let opening = AXUIElementGetPid(element, &owner) == .success
                            && !manager.managedOwners.contains(owner)
                        manager.focusChanged(after: opening ? 0 : 24)
                    case kAXTitleChangedNotification:
                        if Window.rules.contains(where: { $0.scope == .title }) { manager.schedule() }
                    case kAXWindowCreatedNotification:
                        manager.cache = nil
                        manager.enqueue(after: 0)
                    default: manager.schedule()
                    }
                }
            }, &value) == .success, let observer = value else { continue }
            let root = AXUIElementCreateApplication(pid)
            for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowCreatedNotification,
                         kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
                         kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification] {
                AXObserverAddNotification(observer, root, name as CFString, Unmanaged.passUnretained(self).toOpaque())
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
            observers[pid] = observer
        }
    }

    private func save() -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(journal).write(to: file, options: .atomic)
            return true
        } catch { NSSound.beep(); return false }
    }

    private func restore(_ desktop: Desktop, _ windows: [Window]) {
        returnWork?.cancel()
        spaceFocus.clear(desktop.id)
        scanRetry?.cancel()
        scan.resetObservation()
        snapshot(desktop.id)
        unregister(.toggleFloating)
        cache = nil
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

    private func run(_ command: Command?, retry: Int = 0, eventTime: Double? = nil, fading: UInt32? = nil, floatingTarget: SavedWindow? = nil) {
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
                if cache == nil { enqueue(after: 80) }
                return
            }
        }
        animation.drain()
        if command == .restore { timer?.cancel(); restore(desktop, Window.scan(desktop, restoring: journal)); return }
        var pending = false
        let cached = eventTime == nil ? nil : cache?.refreshed(on: desktop)
        var floating: [Window] = []
        var windows: [Window]
        if let cached {
            windows = cached
            Performance.shared.hits += 1
        } else {
            cache = nil
            windows = Window.scan(desktop, fading: fading, onFloating: { floating.append($0) },
                                  pending: { pending = true })
            if eventTime != nil { Performance.shared.scans += 1 }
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
                  let layout = layouts[desktop.id], Desktop.current()?.id == desktop.id else { return }
            animation.cancel()
            cache = nil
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
            scanRetry?.cancel()
            let waiting = scan.shouldWait(space: space, reference: reference, live: windows.map(\.record),
                                          excluding: exceptions, now: ProcessInfo.processInfo.systemUptime,
                                          sameDesktop: lastSpace == space && !pending && spaceSync == nil) {
                Window.visibleIDs(includingOffscreen: true)
            }
            if waiting || scan.needsFollowUp {
                // Check once more after a confirmed absence: a late AX window may not send a creation event.
                let work = DispatchWorkItem { [weak self] in
                    self?.scanRetry = nil
                    guard let self, Desktop.currentID() == space else { return }
                    if waiting && command != nil { self.syncNavigation() }
                    else { self.run(nil) }
                }
                scanRetry = work
                DispatchQueue.main.asyncAfter(deadline: .now() + (waiting ? 0.21 : 1.5), execute: work)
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
            timer?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.timer = nil
                guard let self, Desktop.current()?.id == desktop.id else { return }
                if self.layouts[desktop.id] == nil && command == .tile {
                    self.run(.tile, retry: retry)
                } else { self.run(nil) }
            }
            timer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        }
        // Wait for AX to report the rest of a saved stack before pruning it.
        if pending && retry < 3 && command == .tile && layouts[desktop.id] == nil
            && journal.snapshots?[desktop.id] != nil { return }
        let ids = windows.map(\.id)
        guard let first = ids.first else { navigation(false); return }
        let focused = Window.focusedID()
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
        if layouts[desktop.id] != nil && !navigation(eligible && ids.count > 1) { NSSound.beep(); return }
        if command == nil {
            if lastSpace == desktop.id && ids == lastIDs && lastIDs.first == front { return }
        }
        let returning = layouts[desktop.id] == nil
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
            focus = next
        }
        let oldOffset = strip.offset
        let frames: [UInt32: CGRect]
        if let prior = cache?.frames,
           let shifted = strip.translating(prior, focus: focus, in: area, gap: gaps.spacing) {
            frames = shifted
        } else {
            frames = strip.allFrames(in: area, minimums: minimums, focus: focus, gap: gaps.spacing)
        }
        let participants = windows.filter { frames[$0.id] != nil }
        guard let selected = participants.first(where: { $0.id == focus }),
              Desktop.current()?.id == desktop.id else { return }
        guard navigation(eligible && ids.count > 1) else { NSSound.beep(); return }
        // Back up every window before moving it, including the incoming and outgoing edges.
        let before = journal
        for w in participants { journal.remember(w.record) }
        if journal.entries != before.entries && !save() {
            journal = before
            navigation(false)
            return
        }
        if !pending && participants.count == windows.count {
            let expiry = cache?.expires ?? (ProcessInfo.processInfo.systemUptime + 1.5)
            cache = NavigationCache(desktop: desktop, windows: windows, expires: expiry, frames: frames)
        }
        let arrivals = reflow ? Set(ids).subtracting(lastIDs) : []
        layouts[desktop.id] = strip
        diagramFrames[desktop.id] = frames
        snapshotTimer?.cancel()
        let flush = DispatchWorkItem { [weak self] in self?.flushLayouts() }
        snapshotTimer = flush
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: flush)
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
        if animation.isRunning, !reflow { monitor.scrollMenu(desktop, focus: focus) }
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
        monitor.tabs.prepare(strip, windows: participants)
        monitor.schedule()
        if let closed {
            recoverAfterClose(closed, target: selected, began: ProcessInfo.processInfo.systemUptime)
        }
        guard eligible, Desktop.current()?.id == desktop.id else { return }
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
        raise(selected, activate: command != nil && focus != actual, reason: command.map { String(describing: $0) } ?? "reconcile")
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

    private func raise(_ selected: Window, activate: Bool, reason: String) {
        if activate { expectedFocus = (selected.id, ProcessInfo.processInfo.systemUptime + 0.20) }
        applyFocus(selected, activate: activate, reason: reason)
    }

    private func applyFocus(_ selected: Window, activate: Bool, reason: String) {
        let trace = ZOrderTrace.shared
        if activate {
            if !selected.app.isActive {
                trace.perform(selected, "activate", reason) { selected.app.activate() }
            }
            trace.perform(selected, "AXMain", reason) {
                AXUIElementSetAttributeValue(selected.ax, kAXMainAttribute as CFString, kCFBooleanTrue) == .success
            }
            trace.perform(selected, "AXFocusedWindow", reason) {
                AXUIElementSetAttributeValue(AXUIElementCreateApplication(selected.record.pid),
                                             kAXFocusedWindowAttribute as CFString, selected.ax) == .success
            }
        }
        trace.perform(selected, "AXRaise", reason) {
            AXUIElementPerformAction(selected.ax, kAXRaiseAction as CFString) == .success
        }
    }

    private func focusFromMenu(_ item: SavedWindow) {
        guard !movingWindow, AXIsProcessTrusted(), let desktop = Desktop.current(), desktop.id == item.space,
              let selected = Window.scan(desktop).first(where: { $0.record.matches(item) }),
              Desktop.currentID() == desktop.id, desktop.contains(item.id) else { NSSound.beep(); return }
        activateWindow(selected, reason: "menu")
    }

    private func activateWindow(_ selected: Window, reason: String) {
        animation.handoff = nil
        expectedFocus = nil
        applyFocus(selected, activate: true, reason: reason)
        focusChanged()
        monitor.schedule()
    }

    private func quit() {
        animation.drain()
        timer?.cancel()
        if AXIsProcessTrusted(), let desktop = Desktop.current(), layouts[desktop.id] != nil {
            restore(desktop, Window.scan(desktop, restoring: journal))
        }
        NSApp.terminate(nil)
    }
}

extension Manager {
    private func refreshKeyboard(force: Bool) {
        let next = NativeKeys.read()
        guard force || next != keyboard.system else { return }
        let navigating = Shortcut.navigation.contains { keys[$0.command] != nil }
        let floatingKey = keys[.toggleFloating] != nil || monitor.preferences.managed
        keyboard.system = next
        for key in keyboard.bindings where next.reserved.contains(key.chord) { unregister(key.command) }
        keyboard.conflicts = Set(keyboard.bindings.filter { next.reserved.contains($0.chord) }.map(\.command))
        _ = register(Shortcut.global)
        if navigating { navigation(true) }
        if floatingKey { _ = register(Shortcut.floating) }
        updateSendKeys()
    }

    func updateSendKeys() {
        let system = keyboard.system
        let own = Set(keyboard.bindings.map(\.chord))
        var busy = Set<SpaceTarget>()
        for target in SpaceTarget.allCases {
            let chord = target.proposed
            let collision = own.contains(chord) || system.reserved.contains(chord)
            if collision { busy.insert(target) }
            guard keyboard.supported, system.verified, keyboard.enabled.contains(target),
                  !collision, AXIsProcessTrusted() else {
                if let ref = sendKeys.removeValue(forKey:target) { UnregisterEventHotKey(ref) }
                continue
            }
            if sendKeys[target] != nil { continue }
            var ref: EventHotKeyRef?
            let hot = EventHotKeyID(signature:Self.sendSignature,id:UInt32(target.rawValue))
            if RegisterEventHotKey(UInt32(chord.code),chord.modifiers,hot,
                                   GetApplicationEventTarget(),0,&ref) == noErr, let ref {
                sendKeys[target] = ref
            } else { busy.insert(target) }
        }
        keyboard.busy = busy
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
        cache = nil
        timer?.cancel()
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
        guard !movingWindow, spaceSync == nil, NSEvent.pressedMouseButtons == 0 else {
            throw AgentError("busy", "Hay un traslado o cambio de escritorio en curso.")
        }
        let spaces = SpaceInfo.list()
        guard let active = Desktop.current(),
              let info = spaces.first(where: { $0.id == request.space }), info.current == request.current else {
            throw AgentError.changed
        }
        let desktop = Desktop(id: info.id, area: active.area)
        let inventory = try Window.inventory(desktop)
        let ids = request.operation.ids
        let invalid = AgentError("window_changed", "La ventana no está disponible. Consulta windows list.")
        guard Set(ids).count == ids.count, request.targets.count == ids.count else { throw AgentError.usage }
        for id in ids {
            guard let original = request.targets.first(where: { $0.id == id }),
                  let (app, record) = inventory.first(where: { $0.1.matches(original) }),
                  !app.isTerminated else { throw invalid }
            if let ax = Window.elements(record.pid)[id] {
                let decision = Window.decision(app, ax, layer: 0, area: active.area, size: record.frame.size, id: id)
                guard decision.mode == .tiled || decision.mode == .floating else { throw invalid }
                if case .move = request.operation {
                    guard attribute(ax, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
                          attribute(ax, kAXModalAttribute) as? Bool != true else { throw invalid }
                }
            } else if info.current { throw invalid }
        }
        guard Desktop.currentID() == active.id, ids.allSatisfy(desktop.contains) else { throw AgentError.changed }
        switch request.operation {
        case let .move(id, destination):
            guard destination != info.id, let target = spaces.first(where: { $0.id == destination }),
                  let (app, record) = inventory.first(where: { $0.1.id == id }) else { throw AgentError.usage }
            guard beginMove(record, app: app, from: desktop, to: target) else {
                throw AgentError("move_rejected", "macOS rechazó el traslado.")
            }
            return ActionReply("requested")
        case let .focus(id):
            guard info.current, let (app, record) = inventory.first(where: { $0.1.id == id }),
                  let ax = Window.elements(record.pid)[id] else { throw invalid }
            if let input = request.sessionInput, input != .current() { throw AgentSession.interrupted }
            activateWindow(Window(app: app, ax: ax, record: record), reason: "cli")
            return ActionReply("requested")
        case let .floating(id, desired):
            guard info.current, let strip = layouts[info.id],
                  let record = inventory.first(where: { $0.1.id == id })?.1 else { throw invalid }
            func detached() -> Bool { journal.exceptions?.contains { $0.matches(record) } == true }
            guard detached() || strip.order.contains(id) else { throw invalid }
            if detached() != desired { run(.toggleFloating, floatingTarget: record) }
            guard detached() == desired else { throw invalid }
            return ActionReply("applied")
        case let .arrange(edit):
            guard settings.modes[info.key] == .tiling else {
                throw AgentError("floating_space", "Activa tiling en el escritorio antes de organizar columnas.")
            }
            let records = inventory.map { $0.1 }
            let original = layouts[info.id] ?? journal.snapshots?[info.id]?.survivingLayout(records)
            var strip = original ?? Strip()
            if info.current {
                guard layouts[info.id] != nil, ids.allSatisfy(strip.order.contains),
                      request.targets.allSatisfy({ journal.original(for: $0) != nil }) else { throw invalid }
            } else {
                // Store intent for the next visit. Only the active scan can admit windows into tiling.
                guard request.targets.allSatisfy({ item in
                    journal.exceptions?.contains { $0.matches(item) } != true
                }) else { throw invalid }
                strip.update(windows: strip.order + ids, focused: strip.current)
            }
            let minimums = Dictionary(uniqueKeysWithValues: inventory.map { app, record in
                (record.id, AppSizeConstraints.minimum(app.bundleIdentifier ?? ""))
            })
            guard let next = strip.arranging(edit, box: settings.gaps.box(active.area),
                                            gap: settings.gaps.spacing, minimums: minimums) else {
                throw AgentError("invalid_layout", "Comprueba las columnas de origen y los tamaños mínimos.")
            }
            let before = journal
            if journal.snapshots == nil { journal.snapshots = [:] }
            journal.snapshots?[info.id] = LayoutSnapshot(next, members: records)
            guard save() else { journal = before; throw AgentError("save_failed", "No se pudo guardar la distribución.") }
            if !info.current {
                layouts[info.id] = nil
                diagramFrames[info.id] = nil
                return ActionReply("saved_for_visit")
            }
            animation.cancel()
            cache = nil
            layouts[info.id] = next
            run(.tile)
            guard Desktop.currentID() == info.id, let applied = layouts[info.id],
                  applied.columnInfo == next.columnInfo else {
                throw AgentError("unconfirmed", "La distribución cambió. Comprueba layout show.")
            }
            return ActionReply("applied")
        }
    }
}
