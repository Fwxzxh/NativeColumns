import AppKit
import Columns

struct WindowAction: Codable, Sendable {
    enum Operation: Codable, Sendable {
        case arrange(Arrangement)
        case focus(UInt32)
        case floating(UInt32, Bool)
        case move(UInt32, destination: UInt64)

        var ids: [UInt32] {
            switch self {
            case let .arrange(edit): edit.ids
            case let .focus(id), let .floating(id,_), let .move(id,_): [id]
            }
        }
    }
    let space: UInt64
    let current: Bool
    let operation: Operation
    let targets: [SavedWindow]
    var sessionInput: SessionInput? = nil
}

struct ActionReply: Codable, Sendable {
    let status: String
    let error: String?
    let message: String?

    init(_ status: String, error: String? = nil, message: String? = nil) {
        self.status = status
        self.error = error
        self.message = message
    }
}

// Separate from the public read-only port. Rotate its private name on every launch.
@MainActor enum ActionPort {
    private static let file = Configuration.directory.appendingPathComponent("action-port")
    private static var port: CFMessagePort?
    private static var handler: ((WindowAction) throws -> ActionReply)?

    static var scratchpad: ((Scratchpad.Request, UInt32?) throws -> ActionReply)?
    private static weak var preferences: Preferences?
    static func start(preferences: Preferences, _ apply: @escaping (WindowAction) throws -> ActionReply) {
        let name = "local.nativecolumns.actions." + UUID().uuidString
        self.preferences = preferences
        handler = apply
        port = CFMessagePortCreateLocal(nil, name as CFString, { _, message, payload, _ in
            guard let payload, CFDataGetLength(payload) <= 16384 else { return nil }
            let data = payload as Data
            let reply: Data? = MainActor.assumeIsolated {
                guard let handler = ActionPort.handler else { return nil }
                do {
                    if message == 9, let scratchpad = ActionPort.scratchpad {
                        let request = try JSONDecoder().decode(Scratchpad.Input.self, from: data)
                        return try JSONEncoder().encode(scratchpad(request.action, request.id))
                    }
                    if message == 8, let preferences = ActionPort.preferences {
                        return try JSONDecoder().decode(SettingsRequest.self, from: data).execute(preferences)
                    }
                    if message == 7 {
                        let request = try JSONDecoder().decode(AgentSession.Request.self, from: data)
                        return try JSONEncoder().encode(AgentSession.handle(request))
                    }
                    if message == 6 {
                        let show = try JSONDecoder().decode(Bool.self, from: data)
                        if show { Navigator.shared.showPanel() } else { Navigator.dismissIfOpen() }
                        return try JSONEncoder().encode(["visible": Navigator.shared.isVisible])
                    }
                    if message == 5 {
                        let query = try JSONDecoder().decode(AutoQuery.self, from: data)
                        return try JSONEncoder().encode(PasskeyCapture.shared.handle(query))
                    }
                    if message == 4 {
                        let query = try JSONDecoder().decode(TraceRequest.self, from: data)
                        return try JSONEncoder().encode(ZOrderTrace.shared.handle(query))
                    }
                    if message == 3, let preferences = ActionPort.preferences {
                        let mode = try JSONDecoder().decode(MotionQuery.self, from: data)
                        if let setting = WriteMode(rawValue: mode.rawValue) { preferences.writeMode = setting }
                        return try JSONEncoder().encode(["mode": preferences.writeMode.rawValue])
                    }
                    if message == 2 {
                        let query = try JSONDecoder().decode(TelemetryQuery.self, from: data)
                        if query == .reset { Performance.shared.motion = MotionTelemetry() }
                        return try JSONEncoder().encode(Performance.shared.motion.frames)
                    }
                    guard message == 1 else { throw AgentError.usage }
                    let request = try JSONDecoder().decode(WindowAction.self, from: data)
                    return try JSONEncoder().encode(handler(request))
                } catch {
                    let failure = error as? AgentError ?? AgentError.usage
                    return try? JSONEncoder().encode(ActionReply("failed", error: failure.error, message: failure.message))
                }
            }
            return reply.map { Unmanaged.passRetained($0 as CFData) }
        }, nil, nil)
        guard let port, let source = CFMessagePortCreateRunLoopSource(nil, port, 0) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        do {
            try FileManager.default.createDirectory(at: Configuration.directory, withIntermediateDirectories: true)
            let temp = Configuration.directory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: temp) }
            guard FileManager.default.createFile(atPath: temp.path, contents: Data(name.utf8),
                attributes: [.posixPermissions: 0o600]), rename(temp.path, file.path) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        } catch { NSLog("NativeColumns: no se pudo iniciar el control local.") }
    }

    static func settings(_ request: SettingsRequest) throws -> Data {
        let data = try exchange(8, data: JSONEncoder().encode(request))
        if let failure = try? JSONDecoder().decode(ActionReply.self, from: data), let code = failure.error {
            throw AgentError(code, failure.message ?? code)
        }
        return data
    }

    static func session(_ request: AgentSession.Request) throws -> AgentSession {
        let data = try exchange(7, data: JSONEncoder().encode(request))
        if let failure = try? JSONDecoder().decode(ActionReply.self, from: data), let code = failure.error {
            throw AgentError(code, failure.message ?? code)
        }
        return try JSONDecoder().decode(AgentSession.self, from: data)
    }

    static func terminal(_ request: Scratchpad.Request, id: UInt32? = nil) throws -> ActionReply {
        let data = try exchange(9, data: JSONEncoder().encode(Scratchpad.Input(action: request, id: id)))
        let reply = try JSONDecoder().decode(ActionReply.self, from: data)
        if let error = reply.error { throw AgentError(error, reply.message ?? error) }
        return reply
    }

    static func navigator(_ show: Bool) throws -> [String: Bool] {
        let data = try exchange(6, data: JSONEncoder().encode(show))
        guard let response = try? JSONDecoder().decode([String: Bool].self, from: data) else {
            throw AgentError("navigator_unavailable", "Abre NativeColumns 0.49 o posterior.")
        }
        return response
    }

    static func automatic(_ query: AutoQuery) throws -> AutoReport {
        let data = try exchange(5, data: JSONEncoder().encode(query))
        guard let response = try? JSONDecoder().decode(AutoReport.self, from: data) else {
            throw AgentError("auto_unavailable", "Abre NativeColumns 0.48 o posterior.")
        }
        return response
    }

    static func trace(_ request: TraceRequest) throws -> TraceReply {
        let data = try exchange(4, data: JSONEncoder().encode(request))
        guard let response = try? JSONDecoder().decode(TraceReply.self, from: data) else {
            throw AgentError("trace_unavailable", "Abre NativeColumns 0.47 o posterior.")
        }
        return response
    }

    enum MotionQuery: String, Codable { case show, serial, parallel, adaptive, async }

    static func motion(_ query: MotionQuery) throws -> [String: String] {
        let data = try exchange(3, data: JSONEncoder().encode(query))
        guard let reply = try? JSONDecoder().decode([String: String].self, from: data),
              reply["mode"] != nil else {
            throw AgentError("motion_unavailable", "Abre NativeColumns 0.41 o posterior.")
        }
        return reply
    }

    enum TelemetryQuery: String, Codable { case read, reset }

    static func frames(_ query: TelemetryQuery = .read) throws -> [MotionTelemetry.Frame] {
        let data = try exchange(2, data: JSONEncoder().encode(query))
        guard let frames = try? JSONDecoder().decode([MotionTelemetry.Frame].self, from: data) else {
            throw AgentError("telemetry_unavailable", "Abre NativeColumns 0.40 o posterior.")
        }
        return frames
    }

    private static func exchange(_ message: Int32, data: Data) throws -> Data {
        guard let name = try? String(contentsOf: file, encoding: .utf8),
              let remote = CFMessagePortCreateRemote(nil, name as CFString) else {
            throw AgentError("actions_unavailable", "Abre NativeColumns 0.38 o posterior.")
        }
        var response: Unmanaged<CFData>?
        guard CFMessagePortSendRequest(remote, message, data as CFData, 1, 8,
            CFRunLoopMode.defaultMode.rawValue, &response) == 0, let bytes = response?.takeRetainedValue() else {
            throw AgentError("unconfirmed", "Sin respuesta. Comprueba el estado antes de repetir la operación.")
        }
        return bytes as Data
    }

    static func send(_ action: WindowAction) throws -> ActionReply {
        let data = try exchange(1, data: JSONEncoder().encode(action))
        let reply = try JSONDecoder().decode(ActionReply.self, from: data)
        if let error = reply.error { throw AgentError(error, reply.message ?? error) }
        return reply
    }
}
