import AppKit
import Columns

// On macOS 27 WindowManager exposes the overview directly under its AX application.
@MainActor
struct MissionTransfer {
    static let probe = Notification.Name("local.nativecolumns.testTemporaryWindow")
    static var available: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").isEmpty
    }

    // Never let a notification select another application's window or the manager itself.
    // Only the short-lived CLI process running this same executable can own the probe.
    static func testRequest(_ note: Notification) -> Self? {
        guard let info = note.userInfo, let pid = info["pid"] as? pid_t, pid > 0, pid != getpid(),
              let id = info["window"] as? UInt32, id > 0, let target = info["target"] as? UInt64,
              let sent = info["time"] as? Double, (0...1).contains(ProcessInfo.processInfo.systemUptime - sent),
              let source = Desktop.current(), source.id == info["source"] as? UInt64, source.contains(id)
        else { return nil }
        var path = [UInt8](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
              let executable = Bundle.main.executableURL,
              URL(fileURLWithPath: String(decoding: path.prefix { $0 != 0 }, as: UTF8.self)).resolvingSymlinksInPath().path ==
                executable.resolvingSymlinksInPath().path else { return nil }
        let spaces = SpaceInfo.list()
        guard let destination = spaces.first(where: { $0.id == target && !$0.current }) else { return nil }
        let probe = Self(window: id, owner: pid, source: source, destination: destination, spaces: spaces)
        return probe.windowFrame() == nil ? nil : probe
    }

    let window: UInt32
    let owner: pid_t
    let source: Desktop
    let destination: SpaceInfo
    let spaces: [SpaceInfo]

    private func children(_ item: AXUIElement) -> [AXUIElement] {
        attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private func child(_ parent: AXUIElement, _ identifier: String) -> AXUIElement? {
        children(parent).first { attribute($0, kAXIdentifierAttribute) as? String == identifier }
    }

    private func frame(_ item: AXUIElement) -> CGRect? {
        guard let p = attribute(item, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = attribute(item, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(s as! AXValue, .cgSize, &frame.size) else { return nil }
        return frame
    }

    private func windowFrame() -> CGRect? {
        guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[String:Any]],
              let row = rows.first, row["kCGWindowNumber"] as? UInt32 == window,
              row["kCGWindowOwnerPID"] as? pid_t == owner,
              row["kCGWindowIsOnscreen"] as? Bool == true,
              let bounds = row["kCGWindowBounds"] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }

    private func toggle() -> Bool {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
    }

    private func pause(_ milliseconds: Int) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    private func idle(_ since: TimeInterval, dragging: Bool = false) -> Bool {
        let elapsed = ProcessInfo.processInfo.systemUptime - since
        var types: [CGEventType] = [.rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
        if !dragging { types.append(.leftMouseDown) }
        return !Task.isCancelled && types.allSatisfy {
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) > elapsed
        }
    }

    func perform(testing: Bool = false) async -> String {
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess(),
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first?.processIdentifier,
              let pointer = CGEvent(source: nil)?.location, let events = CGEventSource(stateID: .privateState)
        else { return "accessUnavailable" }
        let dock = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(dock, 0.15)
        guard child(dock, "mc.display") == nil, Desktop.currentID() == source.id, source.contains(window),
              testing || Window.focusedID() == window, NSEvent.pressedMouseButtons == 0,
              windowFrame() != nil else { return "sourceChanged" }
        let began = ProcessInfo.processInfo.systemUptime
        guard toggle() else { return "overviewUnavailable" }
        await pause(520)
        for _ in 0..<8 where child(dock, "mc.display") == nil { await pause(60) }
        guard let overview = child(dock, "mc.display") else { return "overviewMissing" }
        let result = await drag(dock, overview, events, pointer, began)
        if result == "dropped" {
            let target = Desktop(id: destination.id, area: source.area)
            // Dismissing the overview or moving the pointer during commit can cancel the drop.
            for _ in 0..<32 {
                await pause(50)
                if target.contains(window) || Desktop.currentID() != source.id { break }
            }
        }
        if child(dock, "mc.display") != nil, Desktop.currentID() == source.id,
           NSEvent.pressedMouseButtons == 0 {
            _ = toggle()
        }
        await pause(360)
        if result == "dropped", idle(began, dragging: true),
           CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) > 0.4 {
            CGWarpMouseCursorPosition(pointer)
        }
        return result
    }

    private func drag(_ dock: AXUIElement, _ overview: AXUIElement, _ events: CGEventSource,
                      _ pointer: CGPoint, _ began: TimeInterval) async -> String {
        let display = overview
        guard let bar = child(display, "mc.spaces"), let list = child(bar, "mc.spaces.list")
        else { return "spacesMissing" }
        func destinationPoint(expanded: Bool = false) -> CGPoint? {
            let tiles = children(list)
            let frames = tiles.compactMap(frame).sorted { $0.minX < $1.minX }
            guard frames.count == tiles.count, spaces.map(\.id) == SpaceInfo.list().map(\.id) else { return nil }
            guard let point = SpaceTransfer.destination(destination.id, spaces: spaces.map(\.id), tiles: frames),
                  let row = frame(list), let tile = frames.first else { return nil }
            if row.height + 1 < tile.height {
                return expanded ? nil : CGPoint(x: point.x, y: row.midY)
            }
            return point
        }
        guard let initial = destinationPoint() else { return "tilesUnconfirmed" }
        func startPoint() -> CGPoint? {
            guard let bounds = windowFrame() else { return nil }
            let thumbnails = children(display).filter {
                (attribute($0, "wid") as? NSNumber)?.uint32Value == window
            }
            return SpaceTransfer.thumbnail(frame: bounds, candidates: thumbnails.compactMap(frame))
        }
        guard let start = startPoint() else { return "thumbnailUnconfirmed" }
        let screen = CGDisplayBounds(CGMainDisplayID())
        guard screen.contains(start), screen.contains(initial), !start.equalTo(initial) else { return "invalidPoints" }
        guard source.contains(window), idle(began), NSEvent.pressedMouseButtons == 0,
              let current = CGEvent(source: nil)?.location, hypot(current.x-pointer.x,current.y-pointer.y) < 5
        else { return "interruptedBeforeDrag" }

        func post(_ type: CGEventType, _ point: CGPoint) {
            let event = CGEvent(mouseEventSource: events, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            event?.flags = []
            event?.post(tap: .cghidEventTap)
        }
        post(.mouseMoved, start)
        await pause(70)
        guard let checked = startPoint(), hypot(start.x-checked.x,start.y-checked.y) < 4,
              child(dock,"mc.display") != nil, idle(began), NSEvent.pressedMouseButtons == 0
        else { return "thumbnailChanged" }
        post(.leftMouseDown, start)
        let dragStart = ProcessInfo.processInfo.systemUptime
        var last = start
        var completed = false
        defer {
            post(.leftMouseUp, completed ? last : start)
        }
        await pause(90)
        post(.leftMouseDragged, CGPoint(x: start.x, y: start.y - 12))
        await pause(45)
        for i in 1...14 {
            guard idle(dragStart, dragging: true), Desktop.currentID() == source.id,
                  child(dock,"mc.display") != nil else { return "interrupted" }
            let end: CGPoint
            if i < 8 { end = initial }
            else if let updated = destinationPoint(), screen.contains(updated) { end = updated }
            else { return "tilesUnconfirmed" }
            let factor = CGFloat(i) / 14
            last = CGPoint(x: start.x + (end.x-start.x)*factor, y: start.y + (end.y-start.y)*factor)
            post(.leftMouseDragged, last)
            await pause(18)
        }
        for _ in 0..<5 {
            await pause(40)
            guard let updated = destinationPoint(), screen.contains(updated),
                  idle(dragStart, dragging: true) else { return "tilesUnconfirmed" }
            last = updated
            post(.leftMouseDragged, last)
        }
        await pause(50)
        guard let end = destinationPoint(expanded: true), hypot(last.x-end.x,last.y-end.y) < 8,
              child(dock,"mc.display") != nil, idle(dragStart, dragging: true) else { return "tilesUnconfirmed" }
        completed = true
        return "dropped"
    }
}
