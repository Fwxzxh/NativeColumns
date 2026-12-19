// Run with the signed manager open and the navigator closed. No window activation.
import AppKit

enum Check: Error { case permissions, manager, command, timeout, lostFocus, wrongRole, preview }

func attribute(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(item, key as CFString, &value)
    return value
}

func controls(_ root: AXUIElement) -> [String: AXUIElement] {
    var result = [String: AXUIElement]()
    func visit(_ item: AXUIElement, depth: Int) {
        guard depth < 16 else { return }
        if let id = attribute(item, "AXIdentifier") as? String, id.hasPrefix("nativecolumns.") {
            result[id] = item
        }
        for child in attribute(item, "AXChildren") as? [AXUIElement] ?? [] {
            visit(child, depth: depth + 1)
        }
    }
    for window in attribute(root, "AXWindows") as? [AXUIElement] ?? [] { visit(window, depth: 0) }
    return result
}

func run() throws {
    guard AXIsProcessTrusted() else { throw Check.permissions }
    let managers = NSRunningApplication.runningApplications(withBundleIdentifier: "local.nativecolumns.manager")
    guard managers.count == 1, let manager = managers.first, let binary = manager.executableURL else { throw Check.manager }
    let app = AXUIElementCreateApplication(manager.processIdentifier)
    func command(_ args: String...) throws -> [String: Any] {
        let process = Process()
        process.executableURL = binary
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Check.command }
        return reply
    }
    guard controls(app)["nativecolumns.search"] == nil else { throw Check.manager }
    let before = try command("wait", "--settled")
    guard let current = before["spaceNumber"] as? Int else { throw Check.manager }
    _ = try command("navigator", "show")
    defer { _ = try? command("navigator", "hide") }
    for _ in 0..<50 {
        usleep(100000)
        let items = controls(app)
        guard items["nativecolumns.visit"] != nil else { continue }
        guard let field = items["nativecolumns.search"], attribute(field, "AXFocused") as? Bool == true
        else { throw Check.lostFocus }
        for (id, item) in items where id.hasPrefix("nativecolumns.window.") || id.hasPrefix("nativecolumns.space.") {
            guard attribute(item, "AXRole") as? String == "AXButton" else { throw Check.wrongRole }
        }
        let spaces = items.keys.filter { $0.hasPrefix("nativecolumns.space.") }.sorted()
        guard spaces.contains("nativecolumns.space.\(current)") else { throw Check.preview }
        if let key = spaces.last(where: { $0 != "nativecolumns.space.\(current)" }),
           let button = items[key], let number = key.split(separator: ".").last {
            guard AXUIElementPerformAction(button, "AXPress" as CFString) == .success else { throw Check.preview }
            usleep(200000)
            guard let visit = controls(app)["nativecolumns.visit"],
                  ["AXTitle", "AXDescription"].contains(where: {
                      (attribute(visit, $0) as? String)?.hasSuffix(" \(number)") == true
                  }) else { throw Check.preview }
        }
        _ = try command("navigator", "hide")
        let after = try command("wait", "--settled")
        guard current == after["spaceNumber"] as? Int, before["focused"] as? Int == after["focused"] as? Int
        else { throw Check.lostFocus }
        print("Navigator AX checks passed (\(spaces.count) desktops)")
        return
    }
    throw Check.timeout
}

do { try run() } catch { print("Navigator check failed:", error); exit(1) }
