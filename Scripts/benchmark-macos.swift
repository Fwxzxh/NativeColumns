// Persistent, read-only macOS window adapter. No NativeColumns imports or IPC.
// One JSON request per line, with a list of app or bundle substrings.
import AppKit

typealias WindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> Int32
let useAX = CommandLine.arguments.contains("--ax")
func isLocked() -> Bool {
    (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
}

struct Item: Encodable {
    let app, bundle: String
    let id: UInt32
    let frame: CGRect
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

func windows(_ queries: [String]) throws -> [Item] {
    func matches(_ name: String, _ bundle: String) -> Bool {
        queries.contains { name.localizedCaseInsensitiveContains($0) || bundle.localizedCaseInsensitiveContains($0) }
    }
    if !useAX {
        guard let stack = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], 0)
            as? [[String: Any]] else { throw AXFailure.unavailable }
        return stack.compactMap { row in
            guard row["kCGWindowLayer"] as? Int == 0,
                  let pid = row["kCGWindowOwnerPID"] as? pid_t,
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular, !app.isHidden,
                  let id = row["kCGWindowNumber"] as? UInt32,
                  let bounds = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), !frame.isEmpty else { return nil }
            let name = app.localizedName ?? ""
            let bundle = app.bundleIdentifier ?? ""
            guard matches(name, bundle)
            else { return nil }
            return Item(app: name, bundle: bundle, id: id, frame: frame)
        }
    }
    guard AXIsProcessTrusted(), !isLocked(),
          let symbol = dlsym(dlopen(nil, RTLD_LAZY), "_AXUIElementGetWindow") else { throw AXFailure.unavailable }
    let readID = unsafeBitCast(symbol, to: WindowID.self)
    var result = [Item]()
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isHidden {
        let name = app.localizedName ?? ""
        let bundle = app.bundleIdentifier ?? ""
        guard matches(name, bundle) else { continue }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.5)
        guard let list = attribute(root, kAXWindowsAttribute) as? [AXUIElement] else {
            throw AXFailure.unavailable
        }
        for element in list {
            if attribute(element, kAXMinimizedAttribute) as? Bool == true { continue }
            var id: UInt32 = 0
            var position = CGPoint.zero
            var size = CGSize.zero
            guard readID(element, &id) == 0, id != 0,
                  let p = attribute(element, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
                  let s = attribute(element, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID(),
                  AXValueGetValue(p as! AXValue, .cgPoint, &position),
                  AXValueGetValue(s as! AXValue, .cgSize, &size) else { throw AXFailure.unavailable }
            result.append(Item(app: name, bundle: bundle, id: id, frame: CGRect(origin: position, size: size)))
        }
    }
    return result
}

enum AXFailure: Error { case unavailable }
let locked = isLocked()
FileHandle.standardOutput.write(Data((locked ? "locked\n" : "unlocked\n").utf8))
while let line = readLine() {
    autoreleasepool {
        do {
            guard locked == isLocked() else { throw AXFailure.unavailable }
            let query = try JSONDecoder().decode([String].self, from: Data(line.utf8))
            var data = try JSONEncoder().encode(windows(query))
            data.append(10)
            FileHandle.standardOutput.write(data)
        } catch {
            FileHandle.standardOutput.write(Data("null\n".utf8))
        }
    }
}
