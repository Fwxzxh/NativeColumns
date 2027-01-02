import AppKit
import Columns

@MainActor
final class Scratchpad {
    enum Request: String, Codable { case show, hide, toggle, status, assign, next, arrange, add }
    struct Input: Codable {
        let action: Request
        let id: UInt32?
    }
    private let preferences: Preferences
    private let motion = ScratchpadMotion()
    private let bar = ScratchpadBar()
    var apps: [NSRunningApplication] { entries.compactMap(app) }
    private var emptyOpen = false
    var navigationChanged: ((Bool?) -> Void)?
    func activeMember(_ owner: NSRunningApplication) -> UInt32? {
        guard motion.shadeVisible, !emptyOpen, !motion.closing else { return nil }
        return entries.first { $0.pid == owner.processIdentifier && $0.launch == owner.launchDate }?.id
    }
    private var previousFocus: pid_t?
    private var lastFocused: pid_t?

    private func rememberFocus(_ pid: pid_t) {
        guard lastFocused != pid else { return }
        previousFocus = lastFocused
        lastFocused = pid
    }

    func navigate(_ command: Command) {
        guard !motion.closing, !bar.picking, motion.shadeVisible,
              let desktop = Desktop.current(), let active = apps.first(where: { $0.isActive }) else { return }
        let items = entries.compactMap { record -> ScratchpadNavigation.Item? in
            guard app(record)?.isHidden == false, let frame = Window.serverBounds(record.id),
                  frame.intersects(desktop.area) else { return nil }
            return .init(pid: record.pid, frame: frame)
        }
        let current = active.processIdentifier
        rememberFocus(current)
        guard let target = ScratchpadNavigation.target(command, from: current, previous: previousFocus, items: items),
              target != current else { return }
        do {
            switch command {
            case .moveLeft, .moveRight, .swapLeft, .swapRight, .swapUp, .swapDown:
                guard let i = entries.firstIndex(where: { $0.pid == current }),
                      let j = entries.firstIndex(where: { $0.pid == target }) else { return }
                entries.swapAt(i, j)
                _ = try perform(.arrange)
            default:
                try handle(.select(target))
            }
        } catch { NSSound.beep() }
    }
    var animating: Bool { motion.animating }
    private var speed: Double { preferences.motionStyle == .instant ? 0 : preferences.motionSpeed }

    func shutdown() {
        emptyOpen = false
        launchTask?.cancel()
        focusWork.cancel()
        autoHide.cancel()
        shadeWork.cancel()
        raiseWork.cancel()
        motion.cancel()
        saveSizes(entries.compactMap(member))
        motion.dismissShade()
    }

    private let shadeWork = DeferredWork()
    private let raiseWork = DeferredWork()

    private func presentBar(_ apps: [NSRunningApplication], active: pid_t?) {
        bar.present(apps, active: active, animated: speed > 0, pinned: preferences.scratchpadPinned,
                    autoHideBar: preferences.scratchpadAutoHideBar)
    }

    private func showEmpty(on desktop: Desktop) {
        autoHide.cancel()
        shadeWork.cancel()
        raiseWork.cancel()
        let opening = !emptyOpen || motion.closing
        emptyOpen = true
        if opening { motion.animate([], in: desktop.area, opening: true, speed: speed) }
        motion.showShade(below: nil)
        navigationChanged?(false)
        presentBar([], active: nil)
    }

    private func hideEmpty() {
        guard emptyOpen else { return }
        launchTask?.cancel()
        emptyOpen = false
        shadeWork.cancel()
        motion.animate([], in: .zero, opening: false, speed: speed)
    }

    func refreshShade(attempt: Int = 0) {
        shadeWork.schedule(after: .milliseconds(attempt == 0 ? 12 : 50)) { [weak self] in
            guard let self, !self.motion.closing else { return }
            let apps = self.apps
            if apps.isEmpty {
                if (self.emptyOpen || self.motion.shadeVisible), let desktop = Desktop.current() {
                    self.showEmpty(on: desktop)
                } else { self.motion.dismissShade() }
                return
            }
            let front = NSWorkspace.shared.frontmostApplication
            let active = apps.first(where: { $0 == front })
            guard active != nil || (self.preferences.scratchpadPinned && self.motion.shadeVisible),
                  let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]],
                  let bottom = rows.reversed().first(where: { row in
                      self.entries.contains { $0.id == row["kCGWindowNumber"] as? UInt32 &&
                          $0.pid == row["kCGWindowOwnerPID"] as? pid_t }
                  }), let id = bottom["kCGWindowNumber"] as? UInt32 else {
                // AppKit can briefly report neither member as active during a handoff.
                // Keep the shade and registered shortcuts until the transition settles.
                if attempt < 5 && apps.contains(where: { !$0.isHidden }) {
                    self.refreshShade(attempt: attempt + 1)
                } else { self.motion.dismissShade() }
                return
            }
            if let active { self.rememberFocus(active.processIdentifier) }
            self.emptyOpen = false
            self.motion.showShade(below: id)
            self.navigationChanged?(active == nil ? nil : apps.count > 1)
            self.presentBar(apps, active: active?.processIdentifier)
        }
    }
    nonisolated static let bundle = "com.mitchellh.ghostty"
    nonisolated static let prefix = "NativeColumns Scratchpad · "
    nonisolated static func identifies(bundle: String, title: String?) -> Bool {
        guard bundle == Self.bundle, let title, title.hasPrefix(prefix),
              let space = UInt64(title.dropFirst(prefix.count)) else { return false }
        return title == prefix + String(space)
    }

    nonisolated static func initialFrame(_ area: CGRect) -> CGRect {
        let size = CGSize(width: min(1100, area.width * 0.76), height: min(680, area.height * 0.65))
        return CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                      width: size.width, height: size.height).integral
    }

    private let focus: (Window) -> Void
    private let autoHide = DeferredWork()
    private let focusWork = DeferredWork()

    nonisolated static func retryFocus(target: pid_t, id: UInt32, source: pid_t?,
                                       front: pid_t?, focused: UInt32?) -> Bool {
        if front == target { return focused != id }
        return front == nil || front == source
    }

    // Activation and AX focus can settle on different frames after unhide/hide.
    private func focusWindow(_ window: Window, on desktop: Desktop, entering: Bool = true, switching: Bool = false) {
        focusWork.cancel()
        let source = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // A visible app normally restores its key window on activation. Only
        // perform synchronous AX focus writes if that did not happen.
        if !switching || !window.app.activate() { focus(window) }
        focusWork.poll(delaysMS: [35, 65, 110, 160]) { [weak self] in
            guard let self, desktop.isCurrent, !window.app.isTerminated,
                  NSEvent.pressedMouseButtons == 0,
                  !entering || self.entries.contains(where: { $0.matches(window.record) }) else { return false }
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let focused = Window.focusedID()
            guard Self.retryFocus(target: window.record.pid, id: window.id, source: source,
                                  front: front, focused: focused) else {
                if entering && front == window.record.pid { self.refreshShade() }
                return false
            }
            guard entering ? Self.memberships(window.id).contains(desktop.id) : desktop.contains(window.id),
                  !window.app.isHidden else { return entering }
            self.focus(window)
            return true
        }
    }

    nonisolated static func shouldHide(owner: pid_t, activated: pid_t, front: pid_t?,
                                       active: Bool, hidden: Bool) -> Bool {
        front == activated && owner != activated && !active && !hidden
    }

    func applicationActivated(_ destination: NSRunningApplication) {
        guard destination.activationPolicy == .regular, !launching else { return }
        if emptyOpen {
            if !preferences.scratchpadPinned { hideEmpty() }
            return
        }
        guard !entries.isEmpty else { return }
        let activated = destination.processIdentifier
        autoHide.cancel()
        guard !motion.closing else { return }
        if entries.contains(where: { app($0) == destination }) {
            rememberFocus(activated)
            refreshShade()
            return
        }
        raiseWork.cancel()
        if preferences.scratchpadPinned && motion.shadeVisible { refreshShade(); return }
        let candidates = entries.filter { $0.pid != activated && app($0)?.isHidden == false }
        guard !candidates.isEmpty else { refreshShade(); return }
        // Let transient activations settle. Never restore the old focus here:
        // the user has already selected the destination.
        autoHide.schedule(after: .milliseconds(80)) { [weak self] in
            guard let self, !destination.isTerminated, !self.preferences.scratchpadPinned else { return }
            guard NSWorkspace.shared.frontmostApplication == destination,
                  let desktop = Desktop.current() else { return }
            let eligible = candidates.filter { item in
                guard self.entries.contains(item), let owner = self.app(item) else { return false }
                return Self.shouldHide(owner: item.pid, activated: activated,
                    front: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                    active: owner.isActive, hidden: owner.isHidden)
            }
            if !eligible.isEmpty { self.hide(eligible, on: desktop, restoreFocus: false) }
        }
    }

    private func hide(_ items: [SavedWindow], on desktop: Desktop, restoreFocus: Bool) {
        focusWork.cancel()
        raiseWork.cancel()
        shadeWork.cancel()
        let group = items.filter { app($0)?.isHidden == false }.compactMap(member)
        saveSizes(group)
        motion.animate(group, in: desktop.area, opening: false, speed: group.isEmpty ? 0 : speed) { [weak self] in
            guard let self else { return }
            let front = NSWorkspace.shared.frontmostApplication
            let focused = self.entries.contains { self.app($0) == front }
            guard restoreFocus || !focused else { self.refreshShade(); return }
            for item in items where self.entries.contains(item) {
                if let owner = self.app(item), !owner.isHidden { _ = owner.hide() }
            }
            if restoreFocus, focused, let saved = self.previous.removeValue(forKey: desktop.id),
               desktop.isCurrent, let window = self.restorable(saved.id, on: desktop),
               window.record.matches(saved) { self.focusWindow(window, on: desktop, entering: false) }
        }
    }

    private var previous: [UInt64: SavedWindow] = [:]
    private var launchTask: Task<Void, Never>?
    private var launching: Bool { launchTask != nil }
    private static let key = "scratchpad.global.v1"
    private var entries: [SavedWindow] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key) }
    }

    init(preferences: Preferences, visibility: @escaping (Double, Bool) -> Void, focus: @escaping (Window) -> Void) {
        self.preferences = preferences
        self.focus = focus
        entries = UserDefaults.standard.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode([SavedWindow].self, from: $0)
        } ?? []
        motion.dim = preferences.scratchpadDim
        motion.configureEmpty(add: { [weak bar] in bar?.openAddMenu() },
                              dismiss: { [weak self] in self?.hideEmpty() })
        bar.favorites = { [weak preferences] in preferences?.scratchpadFavorites ?? [] }
        preferences.updateScratchpad = { [weak self] in
            guard let self else { return }
            motion.dim = self.preferences.scratchpadDim
            if self.preferences.scratchpadPinned { autoHide.cancel() }
            if motion.shadeVisible {
                if !self.preferences.scratchpadPinned, !emptyOpen, let front = NSWorkspace.shared.frontmostApplication {
                    applicationActivated(front)
                } else { refreshShade() }
            }
        }
        motion.onVisibility = { [weak self, weak bar, weak motion] value in
            if value == 0 && motion?.shadeVisible == false { self?.navigationChanged?(nil) }
            visibility(value, motion?.shadeEmpty == true)
            bar?.visibility(value)
        }
        bar.action = { [weak self] action in
            guard let self, !motion.closing else { return }
            do { try handle(action) }
            catch { bar.showError((error as? AgentError)?.message ?? "No se pudo cambiar el scratchpad.") }
        }
    }

    private func handle(_ action: ScratchpadBar.Action) throws {
        guard let desktop = Desktop.current(), motion.shadeVisible
            else { throw AgentError.changed }
        switch action {
        case .pin: preferences.scratchpadPinned.toggle()
        case .favorite(let bundle): try openFavorite(bundle, on: desktop)
        case .terminal: _ = try launch(on: desktop, current: Window.focusedID())
        case .select(let pid):
            guard let item = entries.first(where: { $0.pid == pid }), let window = member(item)
                else { throw AgentError.changed }
            autoHide.cancel()
            raiseWork.cancel()
            presentBar(apps, active: pid)
            focusWindow(window, on: desktop, switching: !window.app.isHidden)
        case .move(let pid, let destination):
            guard pid != destination, let from = entries.firstIndex(where: { $0.pid == pid }),
                  let to = entries.firstIndex(where: { $0.pid == destination }) else { return }
            var reordered = entries
            reordered.insert(reordered.remove(at: from), at: to)
            entries = reordered
            _ = try perform(.arrange)
        case .remove(let pid):
            guard let index = entries.firstIndex(where: { $0.pid == pid }) else { return }
            motion.cancel()
            try restore(member(entries[index])?.record ?? entries[index], to: desktop.id)
            entries.remove(at: index)
            if !entries.isEmpty { _ = try perform(.show) }
            refreshShade()
        case .add(let id): _ = try perform(.add, id: id)
        case .arrange: _ = try perform(.arrange)
        case .hide: _ = try perform(.hide)
        }
    }

    nonisolated static func request(for command: Command) -> Request? {
        switch command {
        case .scratchpad: .toggle
        case .scratchpadAssign: .assign
        case .scratchpadNext: .next
        case .scratchpadArrange: .arrange
        default: nil
        }
    }

    nonisolated static func canShare(origin: UInt64, windows: [Set<UInt64>]) -> Bool {
        !windows.isEmpty && windows.allSatisfy { $0 == [origin] }
    }

    private static func memberships(_ id: UInt32) -> Set<UInt64> {
        Set(lookup(cid, 7, [id] as CFArray)?.takeRetainedValue() as? [UInt64] ?? [])
    }

    // These optional SkyLight operations apply to a process, not a window.
    // Confirm actual Space membership before hiding or activating anything.
    private typealias All = @convention(c) (Int32, pid_t) -> Int32
    private typealias One = @convention(c) (Int32, pid_t, UInt64) -> Int32
    private static let all = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSProcessAssignToAllSpaces")
        .map { unsafeBitCast($0, to: All.self) }
    private static let one = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSProcessAssignToSpace")
        .map { unsafeBitCast($0, to: One.self) }

    private func app(_ item: SavedWindow) -> NSRunningApplication? {
        guard let app = NSRunningApplication(processIdentifier: item.pid),
              app.launchDate == item.launch, !app.isTerminated else { return nil }
        return app
    }

    private func restore(_ item: SavedWindow, to space: UInt64) throws {
        guard let owner = app(item), Self.one?(cid, item.pid, space) == 0,
              Self.memberships(item.id) == [space] else { throw AgentError.changed }
        _ = Self.one?(cid, item.pid, 0)
        if owner.isHidden { owner.unhide() }
    }

    private func share(_ item: SavedWindow) throws {
        let spaces = Set(SpaceInfo.list().map(\.id))
        guard !spaces.isEmpty, app(item) != nil, Self.one != nil, Self.all != nil else { throw AgentError.changed }
        let membership = Self.memberships(item.id)
        if spaces.count > 1 && spaces.isSubset(of: membership) { return }
        let windows = Window.elements(item.pid)
        let standard = windows.compactMap { id, ax in
            attribute(ax, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole ? Self.memberships(id) : nil
        }
        guard membership == [item.space], windows[item.id] != nil,
              Self.canShare(origin: item.space, windows: standard) else { throw AgentError("multiple_spaces", "La app tiene ventanas en otros escritorios.") }
        guard Self.all?(cid, item.pid) == 0 else { throw AgentError.changed }
        guard spaces.isSubset(of: Self.memberships(item.id)) else {
            try restore(item, to: item.space)
            throw AgentError.changed
        }
    }

    private func restorable(_ id: UInt32, on desktop: Desktop) -> Window? {
        // The previous window need not be eligible for tiling.
        guard desktop.contains(id),
              let row = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first,
              let pid = row["kCGWindowOwnerPID"] as? pid_t, pid != getpid(),
              let app = NSRunningApplication(processIdentifier: pid), !app.isHidden,
              let launch = app.launchDate, let ax = Window.elements(pid)[id],
              attribute(ax, kAXMinimizedAttribute) as? Bool != true else { return nil }
        return Window(app: app, ax: ax, record: SavedWindow(space: desktop.id, id: id, pid: pid,
                                                            launch: launch, frame: .zero))
    }

    private func adoptTerminal() {
        guard entries.isEmpty, UserDefaults.standard.data(forKey: Self.key) == nil else { return }
        for owner in NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundle) {
            guard let launch = owner.launchDate else { continue }
            for (id, ax) in Window.elements(owner.processIdentifier) {
                let title = attribute(ax, kAXTitleAttribute) as? String
                guard Self.identifies(bundle: Self.bundle, title: title),
                      let origin = Self.memberships(id).first else { continue }
                entries.append(SavedWindow(space: origin, id: id, pid: owner.processIdentifier, launch: launch, frame: .zero))
                return
            }
        }
    }

    private func member(_ item: SavedWindow) -> Window? {
        guard let owner = app(item) else { return nil }
        let windows = Window.elements(item.pid)
        let id = windows[item.id] != nil ? item.id : windows.keys.sorted().first { id in
            guard let ax = windows[id] else { return false }
            return attribute(ax, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole
        }
        guard let id, let ax = windows[id] else { return nil }
        let record = SavedWindow(space: item.space, id: id, pid: item.pid, launch: item.launch, frame: item.frame)
        return Window(app: owner, ax: ax, record: record)
    }

    private func add(_ id: UInt32) throws {
        guard let row = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first,
              row["kCGWindowLayer"] as? Int == 0, let pid = row["kCGWindowOwnerPID"] as? pid_t,
              pid != getpid(), let owner = NSRunningApplication(processIdentifier: pid),
              owner.activationPolicy == .regular, let launch = owner.launchDate,
              let bounds = row["kCGWindowBounds"] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { throw AgentError.changed }
        guard let ax = Window.elements(pid)[id] else {
            throw AgentError("window_unavailable", "Activa la ventana en su escritorio antes de añadirla.")
        }
        guard attribute(ax, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              attribute(ax, kAXModalAttribute) as? Bool != true,
              attribute(ax, "AXFullScreen") as? Bool != true,
              let origin = Self.memberships(id).first, SpaceInfo.list().contains(where: { $0.id == origin }) else { throw AgentError.changed }
        if entries.contains(where: { $0.pid == pid }) { return }
        let record = SavedWindow(space: origin, id: id, pid: pid, launch: launch, frame: frame)
        try share(record)
        entries.append(record)
    }

    private static let sizesKey = "scratchpad.sizes.v1"
    private var savedSizes: [SavedWindow] {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.sizesKey) else { return [] }
            return (try? JSONDecoder().decode([SavedWindow].self, from: data)) ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.sizesKey) }
    }

    // Sample before the slide. Only the size belongs to the user, not the animated offset.
    private func saveSizes(_ group: [Window]) {
        guard !group.isEmpty else { return }
        var saved = savedSizes.filter { item in entries.contains { $0.matches(item) } }
        for window in group where !window.app.isHidden {
            guard let size = Self.size(of: window), size.width > 0, size.height > 0 else { continue }
            let record = window.record
            saved.removeAll { $0.matches(record) }
            saved.append(SavedWindow(space: record.space, id: record.id, pid: record.pid, launch: record.launch,
                                     frame: CGRect(origin: .zero, size: size)))
        }
        if saved != savedSizes { savedSizes = saved }
    }

    private static func size(of window: Window) -> CGSize? {
        guard let raw = attribute(window.ax, kAXSizeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(raw as! AXValue, .cgSize, &size) ? size : nil
    }

    private static func canResize(_ window: Window) -> Bool {
        var flag = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(window.ax, kAXSizeAttribute as CFString, &flag) == .success && flag.boolValue
    }

    private func restoreSizes(_ group: [Window], on desktop: Desktop) {
        let saved = savedSizes
        for window in group where window.app.isHidden {
            guard let item = saved.first(where: { $0.matches(window.record) }),
                  item.frame.width <= desktop.area.width, item.frame.height <= desktop.area.height,
                  let current = Self.size(of: window), current != item.frame.size,
                  Self.canResize(window), desktop.isCurrent else { continue }
            var size = item.frame.size
            if let value = AXValueCreate(.cgSize, &size) { _ = window.writeGeometry(kAXSizeAttribute, value) }
        }
    }

    private func arrange(_ group: [Window], on desktop: Desktop) {
        let rows = CGWindowListCopyWindowInfo(.optionAll, 0) as? [[String: Any]] ?? []
        let members = group.compactMap { window -> ScratchpadLayout.Member? in
            guard let row = rows.first(where: { $0["kCGWindowNumber"] as? UInt32 == window.id }),
                  let bounds = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), !frame.isEmpty else { return nil }
            return .init(id: window.id, size: frame.size, flexible: Self.canResize(window), minimum: window.minimum)
        }
        let frames = ScratchpadLayout.frames(members, in: desktop.area)
        for item in members {
            guard desktop.isCurrent, let frame = frames[item.id], let window = group.first(where: { $0.id == item.id }),
                  Self.memberships(item.id).contains(desktop.id) else { continue }
            if item.flexible && item.size != frame.size {
                var size = frame.size
                if let value = AXValueCreate(.cgSize, &size) { _ = window.writeGeometry(kAXSizeAttribute, value) }
            }
            var origin = frame.origin
            if let value = AXValueCreate(.cgPoint, &origin) { _ = window.writeGeometry(kAXPositionAttribute, value) }
        }
    }

    func perform(_ request: Request, id: UInt32? = nil) throws -> ActionReply {
        guard AXIsProcessTrusted(), let desktop = Desktop.current() else { throw AgentError.changed }
        let space = desktop.id
        if launching {
            if request == .hide || request == .toggle { launchTask?.cancel() }
            else { return ActionReply("launching") }
        }
        adoptTerminal()
        let live = entries.filter { app($0) != nil }
        if live != entries { entries = live }
        let front = NSWorkspace.shared.frontmostApplication
        if request == .next, let front, activeMember(front) != nil, entries.count > 1,
           let index = entries.firstIndex(where: { $0.pid == front.processIdentifier }),
           entries.allSatisfy({ app($0)?.isHidden == false }) {
            try handle(.select(entries[(index + 1) % entries.count].pid))
            return ActionReply("shown")
        }
        let current = Window.focusedID()
        if [.assign, .add, .arrange].contains(request) { motion.cancel() }
        let previousCount = entries.count
        if request == .assign {
            guard let front, front.activationPolicy == .regular, front.processIdentifier != getpid(),
                  let current, desktop.isCurrent else { throw AgentError.changed }
            if let index = entries.firstIndex(where: { $0.pid == front.processIdentifier }) {
                try restore(member(entries[index])?.record ?? entries[index], to: space)
                entries.remove(at: index)
                refreshShade()
                return ActionReply("released")
            }
            try add(current)
        } else if request == .add {
            guard let id else { throw AgentError.usage }
            try add(id)
        }
        guard !entries.isEmpty else {
            switch request {
            case .toggle where emptyOpen, .hide:
                hideEmpty()
                return ActionReply(motion.closing ? "hiding" : "empty")
            case .toggle, .show:
                showEmpty(on: desktop)
                return ActionReply("shown")
            default:
                return ActionReply(emptyOpen ? "empty_open" : "empty")
            }
        }
        emptyOpen = false
        let focused = entries.firstIndex { app($0)?.isActive == true }
        if request == .status {
            let details = entries.compactMap { item -> String? in
                guard let owner = app(item) else { return nil }
                return "\(owner.localizedName ?? "") · \(Self.memberships(item.id).count) escritorios · ventana \(item.id) · \(owner.isHidden ? "oculta" : "visible")"
            }
            let hidden = entries.allSatisfy { app($0)?.isHidden == true }
            let hasFocus = focused.map { entries[$0].id == current } ?? false
            return ActionReply(hidden ? "hidden" : hasFocus ? "focused" : "background", message: details.joined(separator: " | "))
        }
        guard desktop.isCurrent else { throw AgentError.changed }
        autoHide.cancel()
        if request == .hide || (request == .toggle && (focused != nil || motion.shadeVisible) && !motion.closing) {
            if !motion.closing { hide(entries, on: desktop, restoreFocus: focused != nil) }
            return ActionReply("hiding")
        }
        if !entries.contains(where: { $0.pid == front?.processIdentifier }), !motion.closing {
            previous[space] = current.flatMap { restorable($0, on: desktop)?.record }
        }
        let group = entries.compactMap(member)
        guard !group.isEmpty else { throw AgentError("window_missing", "No hay ventanas disponibles.") }
        for window in group { try share(window.record) }
        let records = group.map(\.record)
        if records.count == entries.count && records != entries { entries = records }
        let active = group.firstIndex { $0.app == front }
            ?? group.firstIndex { $0.record.pid == lastFocused } ?? 0
        let selected = request == .next ? (active + 1) % group.count : active
        if group.contains(where: { $0.app.isHidden }) { restoreSizes(group, on: desktop) }
        var repairStack = false
        if motion.closing || (group.allSatisfy({ $0.app.isHidden }) && [.show, .toggle, .next].contains(request)) {
            if group.count > 1 && !motion.closing {
                let frames = group.compactMap { Window.serverBounds($0.id) }
                repairStack = frames.indices.contains { i in
                    frames.prefix(i).contains { ScratchpadNavigation.stacked($0, frames[i]) }
                }
            }
            // Avoid capturing stale pre-resize positions in the slide animation.
            motion.animate(repairStack ? [] : group, in: desktop.area, opening: true, speed: speed)
        }
        for window in group {
            if window.app.isHidden { window.app.unhide() }
            if attribute(window.ax, kAXMinimizedAttribute) as? Bool == true {
                AXUIElementSetAttributeValue(window.ax, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementPerformAction(window.ax, kAXRaiseAction as CFString)
        }
        if repairStack || request == .arrange || entries.count > previousCount {
            arrange(group, on: desktop)
        }
        focusWindow(group[selected], on: desktop)
        // Unhiding an app is asynchronous. A raise issued while hidden can
        // leave its window behind the previously active tiled window.
        raiseWork.poll(delaysMS: [75, 130, 160]) { [weak self] in
            guard let self, desktop.isCurrent,
                  let front = NSWorkspace.shared.frontmostApplication,
                  let active = group.first(where: { $0.app == front }),
                  group.allSatisfy({ self.entries.contains($0.record) }) else { return false }
            let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]] ?? []
            let order = rows.compactMap { row -> UInt32? in
                guard row["kCGWindowLayer"] as? Int == 0,
                      row["kCGWindowOwnerPID"] as? pid_t != getpid() else { return nil }
                return row["kCGWindowNumber"] as? UInt32
            }
            let ids = Set(group.map(\.id))
            guard Set(order.prefix(group.count)) != ids else {
                if !self.motion.shadeVisible { self.refreshShade() }
                return false
            }
            for window in group where window.id != active.id && !window.app.isHidden {
                AXUIElementPerformAction(window.ax, kAXRaiseAction as CFString)
            }
            AXUIElementPerformAction(active.ax, kAXRaiseAction as CFString)
            self.refreshShade()
            return true
        }
        refreshShade()
        return ActionReply(request == .assign || request == .add ? "assigned" : "shown")
    }

    private func openFavorite(_ bundle: String, on desktop: Desktop) throws {
        guard !launching, preferences.scratchpadFavorites.contains(bundle),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { throw AgentError.changed }
        launchTask = Task { @MainActor in
            defer { launchTask = nil }
            do {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                let owner = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
                for _ in 0..<40 {
                    guard !Task.isCancelled, desktop.isCurrent, !owner.isTerminated, motion.shadeVisible, !motion.closing else { return }
                    if let id = Window.elements(owner.processIdentifier).first(where: { id, ax in
                        desktop.contains(id) && attribute(ax, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole
                            && attribute(ax, kAXModalAttribute) as? Bool != true
                    })?.key {
                        launchTask = nil
                        _ = try perform(.add, id: id)
                        return
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
                bar.showError("Abre una ventana de la app en este escritorio para añadirla.")
            } catch {
                guard !Task.isCancelled, bar.isVisible else { return }
                bar.showError((error as? AgentError)?.message ?? "No se pudo abrir la aplicación.")
            }
        }
    }

    private func launch(on desktop: Desktop, current: UInt32?) throws -> ActionReply {
        guard !launching, emptyOpen else { throw AgentError.changed }
        let space = desktop.id
        previous[space] = current.flatMap { restorable($0, on: desktop)?.record }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundle) else {
            throw AgentError("ghostty_missing", "Instala Ghostty para usar la terminal flotante.")
        }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--title=" + Self.prefix + String(space), "--window-save-state=never",
                            "--initial-window=true", "--quit-after-last-window-closed=true"]
        launchTask = Task { @MainActor in
            defer { launchTask = nil }
            do {
                let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
                for _ in 0..<40 {
                    guard !Task.isCancelled, emptyOpen, desktop.isCurrent, !app.isTerminated else { return }
                    if let launch = app.launchDate,
                       let (id, ax) = Window.elements(app.processIdentifier).first(where: {
                           attribute($0.value, kAXTitleAttribute) as? String == Self.prefix + String(space)
                       }), desktop.contains(id) {
                        let record = SavedWindow(space: space, id: id, pid: app.processIdentifier, launch: launch, frame: .zero)
                        let window = Window(app: app, ax: ax, record: record)
                        _ = window.place(Self.initialFrame(ScratchpadLayout.contentArea(desktop.area)), on: desktop)
                        try share(record)
                        entries.insert(record, at: 0)
                        emptyOpen = false
                        focusWindow(window, on: desktop)
                        refreshShade()
                        return
                    }
                    try await Task.sleep(for: .milliseconds(75))
                }
            } catch {
                if !Task.isCancelled { NSSound.beep() }
                return
            }
            NSSound.beep()
        }
        return ActionReply("launching")
    }
}
