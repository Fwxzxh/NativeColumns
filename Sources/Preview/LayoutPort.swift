import AppKit
import Columns

struct LayoutState: Codable {
    let space: UInt64
    let strip: Strip?
    let frames: [UInt32: CGRect]
    var animating: Bool?
    var busy: Bool?
    var outlineID: UInt32?

    struct Report: Encodable {
        struct Frame: Encodable {
            let x, y, width, height: CGFloat
        }
        let space: UInt64
        let spaceNumber: Int
        let current: Bool
        let source: String
        let lastFocused: UInt32?
        let mode: LayoutMode
        let focused: UInt32?
        let columns: [Strip.ColumnInfo]
        let offset: CGFloat
        let frames: [String: Frame]
    }

    func report(info: SpaceInfo, mode: LayoutMode, source: String,
                focused: UInt32? = nil, lastFocused: UInt32? = nil) -> Report {
        let geometry = Dictionary(uniqueKeysWithValues: frames.map { id, rect in
            (String(id), Report.Frame(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height))
        })
        return Report(space: space, spaceNumber: info.number, current: info.current,
                      source: source, lastFocused: lastFocused, mode: mode,
                      focused: focused, columns: strip?.columnInfo ?? [],
                      offset: strip?.offset ?? 0, frames: geometry)
    }
}

// Read-only, on demand. Never send AX titles or accept commands through the port.
@MainActor enum LayoutPort {
    private static let name = "local.nativecolumns.layout.\(getuid())" as CFString
    private static var port: CFMessagePort?
    private static var read: (() -> LayoutState?)?

    static func start(_ snapshot: @escaping () -> LayoutState?) {
        read = snapshot
        port = CFMessagePortCreateLocal(nil, name, { _, _, _, _ in
            let data: Data? = MainActor.assumeIsolated {
                guard let state = LayoutPort.read?() else { return nil }
                return try? JSONEncoder().encode(state)
            }
            return data.map { Unmanaged.passRetained($0 as CFData) }
        }, nil, nil)
        if let port, let source = CFMessagePortCreateRunLoopSource(nil, port, 0) {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    static func current() throws -> LayoutState {
        var result: Unmanaged<CFData>?
        guard let remote = CFMessagePortCreateRemote(nil, name),
              CFMessagePortSendRequest(remote, 1, nil, 1, 2, CFRunLoopMode.defaultMode.rawValue, &result) == 0,
              let data = result?.takeRetainedValue() else {
            throw AgentError("layout_unavailable", "Abre NativeColumns 0.36 o posterior en un escritorio normal.")
        }
        return try JSONDecoder().decode(LayoutState.self, from: data as Data)
    }
}
