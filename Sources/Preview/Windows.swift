import AppKit
import Columns

typealias AXID = @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> Int32

@MainActor
struct Desktop {
    let id: UInt64
    let area: CGRect
    // The slide already has a validated desktop. Avoid rebuilding the
    // managed display dictionaries for every intermediate position.
    private typealias ActiveSpace = @convention(c) (Int32) -> UInt64
    private static let activeSpace = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSGetActiveSpace")
        .map { unsafeBitCast($0, to: ActiveSpace.self) }

    func allowsSlide(final: Bool) -> Bool {
        allowsSlide(final: final, screens: NSScreen.screens.count,
                    active: Self.activeSpace?(cid), current: Self.currentID())
    }

    func allowsSlide(final: Bool, screens: Int, active: @autoclosure () -> UInt64?,
                     current: @autoclosure () -> UInt64?) -> Bool {
        guard screens == 1 else { return false }
        return (!final && active() == id) || current() == id
    }

    static func currentID() -> UInt64? {
        guard let displays = readDisplays(cid)?.takeRetainedValue() as? [[String: Any]], displays.count == 1,
              let space = displays.first?["Current Space"] as? [String: Any],
              space["type"] as? Int == 0, let id = space["ManagedSpaceID"] as? UInt64 else { return nil }
        return id
    }
    // Revalidate the Space and display topology without reading the screen geometry again.
    var isCurrent: Bool { Self.currentID() == id && NSScreen.screens.count == 1 }

    static func current() -> Desktop? {
        currentID().flatMap { onSingleScreen(id: $0) }
    }
    static func onSingleScreen(id: UInt64) -> Desktop? {
        guard NSScreen.screens.count == 1, let screen = NSScreen.screens.first else { return nil }
        let f = screen.visibleFrame
        return Desktop(id: id, area: CGRect(x: f.minX, y: screen.frame.maxY - f.maxY,
                                            width: f.width, height: f.height))
    }
    func contains(_ number: UInt32) -> Bool {
        let spaces = lookup(cid, 7, [NSNumber(value: number)] as CFArray)?.takeRetainedValue() as? [UInt64]
        return spaces == [id]
    }
}

func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &result)
    return result
}

@MainActor
struct Window {
    private typealias Bounds = @convention(c) (Int32, UInt32, UnsafeMutablePointer<CGRect>) -> Int32
    private static let bounds = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSGetWindowBounds")
        .map { unsafeBitCast($0, to: Bounds.self) }

    // Read the current window rectangle without an AX round trip to the app.
    static func serverBounds(_ id: UInt32) -> CGRect? {
        var rect = CGRect.zero
        if let bounds {
            guard bounds(cid, id, &rect) == 0, !rect.isEmpty else { return nil }
            return rect
        }
        guard let row = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first,
              let dict = row["kCGWindowBounds"] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: dict), !frame.isEmpty else { return nil }
        return frame
    }

    // CGWindowList includes the translation of the whole Space during
    // Mission Control. Use the local frame before testing visibility or
    // deriving a column path. Keep the list as a fallback on older systems.
    static func navigationFrame(_ id: UInt32, listed: CGRect, area: CGRect) -> CGRect? {
        navigationFrame(listed: listed, local: bounds == nil ? nil : serverBounds(id), area: area)
    }

    nonisolated static func navigationFrame(listed: CGRect, local: CGRect?, area: CGRect) -> CGRect? {
        let frame = local ?? listed
        return !frame.isEmpty && frame.intersects(area) ? frame : nil
    }

    static var gaps = Gaps()
    static var rules: [WindowRule] = []
    static var originalSize: ((UInt32, NSRunningApplication) -> CGSize?)?
    private nonisolated static let readWindowID: AXID? = dlsym(dlopen(nil, RTLD_LAZY), "_AXUIElementGetWindow")
        .map { unsafeBitCast($0, to: AXID.self) }
    let app: NSRunningApplication
    let ax: AXUIElement
    let record: SavedWindow
    var initialWidth: Int? = nil
    var id: UInt32 { record.id }

    var minimum: CGSize { AppSizeConstraints.minimum(app.bundleIdentifier ?? "") }

    static func decision(_ app: NSRunningApplication, _ ax: AXUIElement?, layer: Int,
                         area: CGRect, size: CGSize, id: UInt32,
                         inspect: ((WindowFacts) -> Void)? = nil) -> Decision {
        var facts = WindowFacts(app.bundleIdentifier ?? "")
        facts.layer = layer
        facts.size = size
        if let ax {
            // Fetch classification attributes in one IPC round trip per window.
            // AX returns an error value in place of each unsupported attribute.
            var keys = [kAXRoleAttribute, kAXSubroleAttribute, kAXModalAttribute,
                        kAXMinimizedAttribute, "AXFullScreen", kAXParentAttribute]
            let isArdia = facts.bundle == WindowRules.ardia
            let needsTitle = facts.bundle == Scratchpad.bundle || isArdia || WindowRules.browser(facts.bundle)
                || rules.contains { $0.bundle == facts.bundle && $0.scope == .title }
            if needsTitle { keys.append(kAXTitleAttribute) }
            if isArdia { keys.append(kAXSizeAttribute) }
            var values: CFArray?
            let status = AXUIElementCopyMultipleAttributeValues(ax, keys as CFArray, [], &values)
            let batch = values as? [AnyObject]
            func read(_ key: String) -> CFTypeRef? {
                guard status == .success, let batch, batch.count == keys.count,
                      let index = keys.firstIndex(of: key) else { return attribute(ax, key) }
                let value = batch[index]
                if CFGetTypeID(value) == AXValueGetTypeID(),
                   AXValueGetType(value as! AXValue) == .axError { return nil }
                return value
            }
            facts.role = read(kAXRoleAttribute) as? String
            facts.subrole = read(kAXSubroleAttribute) as? String
            facts.modal = read(kAXModalAttribute) as? Bool == true
            facts.minimized = read(kAXMinimizedAttribute) as? Bool == true
            facts.fullscreen = read("AXFullScreen") as? Bool == true
            if let parent = read(kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() {
                facts.child = attribute(parent as! AXUIElement, kAXRoleAttribute) as? String == kAXWindowRole
            }
            if needsTitle { facts.title = read(kAXTitleAttribute) as? String }
            // WindowServer reports a scaled rectangle during AppKit's opening animation.
            if isArdia, let value = read(kAXSizeAttribute), CFGetTypeID(value) == AXValueGetTypeID() {
                var logical = CGSize.zero
                if AXValueGetValue(value as! AXValue, .cgSize, &logical), logical.width > 0, logical.height > 0 {
                    facts.size = logical
                }
            }
            // A tiled passkey panel no longer has its identifying dimensions.
            if isArdia, rules.contains(where: { $0.bundle == facts.bundle }),
               let original = originalSize?(id, app) {
                facts.size = original
            }
            func settable(_ key: String) -> Bool? {
                var flag = DarwinBoolean(false)
                return AXUIElementIsAttributeSettable(ax, key as CFString, &flag) == .success ? flag.boolValue : nil
            }
            facts.movable = settable(kAXPositionAttribute)
            facts.resizable = settable(kAXSizeAttribute)
        }
        inspect?(facts)
        var result = WindowRules.classify(facts, rules: rules)
        if result.mode == .tiled, Scratchpad.identifies(bundle: facts.bundle, title: facts.title) {
            result = Decision(.floating, "Terminal de NativeColumns")
        }
        let minimum = AppSizeConstraints.minimum(facts.bundle)
        if result.mode == .tiled && (minimum.width > gaps.box(area).width || minimum.height > gaps.box(area).height) {
            result = Decision(.floating, "Mínimo mayor que el área útil")
        }
        ZOrderTrace.shared.classified(id, facts: facts, decision: result)
        return result
    }

    static func visibleIDs(includingOffscreen: Bool = false) -> Set<UInt32>? {
        guard let rows = CGWindowListCopyWindowInfo([includingOffscreen ? .optionAll : .optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]] else { return nil }
        return Set(rows.compactMap { $0["kCGWindowNumber"] as? UInt32 })
    }

    enum FocusReading: Equatable {
        case window(UInt32), missing, unavailable
    }

    static func focusReading() -> FocusReading {
        guard let app = NSWorkspace.shared.frontmostApplication else { return .unavailable }
        return focusReading(pid: app.processIdentifier)
    }

    nonisolated static func focusReading(pid: pid_t) -> FocusReading {
        guard let number = readWindowID else { return .unavailable }
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.2)
        var result: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &result)
        if status == .noValue { return .missing }
        guard status == .success, let value = result,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return .unavailable }
        var id: UInt32 = 0
        let error = number(value as! AXUIElement, &id)
        if error == AXError.invalidUIElement.rawValue { return .missing }
        return error == 0 && id != 0 ? .window(id) : .unavailable
    }

    static func windowAtPoint(_ point: CGPoint) -> UInt32? {
        guard let number = readWindowID else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.3)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success,
              let element else { return nil }
        var id: UInt32 = 0
        guard number(element, &id) == 0, id != 0 else { return nil }
        return id
    }

    static func focusedID() -> UInt32? {
        if case let .window(id) = focusReading() { return id }
        return nil
    }

    static func isFading(_ row: [String: Any]?) -> Bool {
        guard let alpha = row?["kCGWindowAlpha"] as? Double else { return false }
        return alpha >= 0 && alpha < 0.45
    }

    static func hasNoWindows(_ pid: pid_t) -> Bool {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.05)
        return (attribute(root, kAXWindowsAttribute) as? [AXUIElement])?.isEmpty == true
    }

    // Keep the offscreen inventory separate from the window manager's active scan.
    static func inventory(_ desktop: Desktop) throws -> [(NSRunningApplication, SavedWindow)] {
        guard let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], 0)
                as? [[String: Any]] else { throw AgentError("windows_unavailable", "No se pudo leer WindowServer.") }
        return rows.compactMap { row in
            guard row["kCGWindowLayer"] as? Int == 0, let id = row["kCGWindowNumber"] as? UInt32,
                  let pid = row["kCGWindowOwnerPID"] as? pid_t,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  let launch = app.launchDate, !app.isHidden,
                  let bounds = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.intersects(desktop.area),
                  desktop.contains(id) else { return nil }
            return (app, SavedWindow(space: desktop.id, id: id, pid: pid, launch: launch, frame: frame))
        }
    }

    static func elements(_ pid: pid_t) -> [UInt32: AXUIElement] {
        guard let number = readWindowID else { return [:] }
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        var result: [UInt32: AXUIElement] = [:]
        for element in attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
            var key: UInt32 = 0
            if number(element, &key) == 0 { result[key] = element }
        }
        return result
    }

    static func scan(_ desktop: Desktop, restoring: Journal? = nil, fading: UInt32? = nil,
                     only ids: Set<UInt32>? = nil, inspect: ((Window, WindowFacts, Decision) -> Void)? = nil,
                     onFloating: (Window) -> Void = { _ in }, pending: () -> Void = {}) -> [Window] {
        guard readWindowID != nil,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]] else { return [] }
        var cache: [pid_t: [UInt32: AXUIElement]] = [:]
        var windows: [Window] = []
        for row in rows {
            guard row["kCGWindowLayer"] as? Int == 0, let id = row["kCGWindowNumber"] as? UInt32,
                  ids?.contains(id) != false, let pid = row["kCGWindowOwnerPID"] as? pid_t,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  let launch = app.launchDate, !app.isHidden,
                  let dict = row["kCGWindowBounds"] as? NSDictionary,
                  let listed = CGRect(dictionaryRepresentation: dict), desktop.contains(id),
                  let frame = navigationFrame(id, listed: listed, area: desktop.area) else { continue }
            if cache[pid] == nil { cache[pid] = elements(pid) }
            guard let ax = cache[pid]?[id] else {
                if id != fading || !isFading(row) { pending() }
                continue
            }
            let record = SavedWindow(space: desktop.id, id: id, pid: pid, launch: launch, frame: frame)
            var facts: WindowFacts?
            let result = decision(app, ax, layer: 0, area: desktop.area, size: frame.size, id: id,
                                  inspect: inspect == nil ? nil : { facts = $0 })
            if let facts { inspect?(Window(app: app, ax: ax, record: record), facts, result) }
            if result.mode == .deferred { pending() }
            // A previously managed utility can still recover its pre-update frame.
            let recovery = result.mode == .floating && restoring?.original(for: record) != nil
                && attribute(ax, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole
                && attribute(ax, kAXModalAttribute) as? Bool != true
            if result.mode == .floating {
                onFloating(Window(app: app, ax: ax, record: record))
            }
            if result.mode == .tiled || recovery {
                windows.append(Window(app: app, ax: ax, record: record, initialWidth: result.initialWidth))
            }
        }
        return windows
    }

    // Move before sizing so the staging rectangle cannot flash over the
    // adjacent column. Some apps clamp offscreen resizes to the visible area.
    func stageOpening(_ frame: CGRect, on desktop: Desktop) -> Bool {
        if desktop.area.contains(frame) || frame.size == record.frame.size {
            return place(frame, on: desktop)
        }
        let edge = CGRect(origin: frame.origin, size: record.frame.size)
        guard place(edge, on: desktop) else { return false }
        var size = frame.size
        var actual = CGSize.zero
        if let value = AXValueCreate(.cgSize, &size),
           writeGeometry(kAXSizeAttribute, value) == .success,
           let read = attribute(ax, kAXSizeAttribute), CFGetTypeID(read) == AXValueGetTypeID(),
           AXValueGetValue(read as! AXValue, .cgSize, &actual),
           abs(actual.width - size.width) <= 1, abs(actual.height - size.height) <= 1 {
            return true
        }
        return place(frame, on: desktop, from: edge)
    }

    func writeGeometry(_ attribute: String, _ value: AXValue) -> AXError {
        let stats = Performance.shared
        guard stats.motion.recording else {
            return AXUIElementSetAttributeValue(ax, attribute as CFString, value)
        }
        let start = CACurrentMediaTime()
        let result = AXUIElementSetAttributeValue(ax, attribute as CFString, value)
        let ms = (CACurrentMediaTime() - start) * 1000
        stats.motion.record(.init(bundle: app.bundleIdentifier ?? "unknown",
            operation: attribute == kAXPositionAttribute ? "position" : "size",
            ms: ms, success: result == .success))
        return result
    }

    func place(_ frame: CGRect, on desktop: Desktop, from previous: CGRect? = nil) -> Bool {
        let current = previous ?? record.frame
        if current == frame { return true }
        guard Desktop.currentID() == desktop.id, desktop.contains(id),
              frame.intersects(desktop.area),
              !app.isTerminated else { return false }
        for step in FrameChange.steps(from: current, to: frame, within: desktop.area) {
            let result: AXError
            switch step {
            case .move(var point):
                guard let value = AXValueCreate(.cgPoint, &point) else { return false }
                result = writeGeometry(kAXPositionAttribute, value)
            case .resize(var size):
                guard let value = AXValueCreate(.cgSize, &size) else { return false }
                result = writeGeometry(kAXSizeAttribute, value)
            }
            guard result == .success else { return false }
        }
        return true
    }
}

extension Window {
    // Recheck geometry and identity even when a previous transition is in flight.
    static func refreshNavigation(_ windows: [Window], on desktop: Desktop) -> [Window]? {
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], 0)
                as? [[String: Any]] else { return nil }
        var remaining = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) })
        var result: [Window] = []
        for row in rows {
            guard let id = row["kCGWindowNumber"] as? UInt32,
                  let w = remaining.removeValue(forKey: id) else { continue }
            guard row["kCGWindowOwnerPID"] as? pid_t == w.record.pid,
                  row["kCGWindowLayer"] as? Int == 0,
                  !w.app.isTerminated, !w.app.isHidden, desktop.contains(id),
                  let dict = row["kCGWindowBounds"] as? NSDictionary,
                  let listed = CGRect(dictionaryRepresentation: dict),
                  let rect = navigationFrame(id, listed: listed, area: desktop.area) else { return nil }
            let updated = SavedWindow(space: desktop.id, id: id, pid: w.record.pid,
                                      launch: w.record.launch, frame: rect)
            result.append(Window(app: w.app, ax: w.ax, record: updated))
        }
        return remaining.isEmpty ? result : nil
    }
}
