import AppKit
import Columns

// Record counts, never key codes, text or pointer positions.
struct SessionInput: Codable, Equatable {
    let counts: [UInt32]

    // The Mission Control chord we post at the HID tap adds exactly one keyDown.
    // Never adopt a fresh baseline: simultaneous keys, clicks and scrolls must still interrupt.
    func afterSpaceShortcut() -> Self {
        var next = counts
        next[0] &+= 1
        return Self(counts: next)
    }

    static func current() -> Self {
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        return Self(counts: types.map { CGEventSource.counterForEventType(.hidSystemState, eventType: $0) })
    }
}

struct SessionFocus: Codable, Equatable {
    let space: UInt64
    let window: SavedWindow?

    func matches(_ other: Self) -> Bool {
        guard space == other.space else { return false }
        if let window, let current = other.window { return window.matches(current) }
        return window == nil && other.window == nil
    }

    @MainActor static func current() throws -> Self {
        guard let desktop = Desktop.current() else { throw AgentError.changed }
        switch Window.focusReading() {
        case .unavailable: throw AgentError.changed
        case .missing: return Self(space: desktop.id, window: nil)
        case .window(let id):
            let record = try Window.inventory(desktop).first { $0.1.id == id }?.1
            guard let record else { throw AgentError.changed }
            return Self(space: desktop.id, window: record)
        }
    }
}

struct AgentSession: Codable {
    let id: UUID
    let origin: SavedWindow
    var input: SessionInput
    let started: TimeInterval
    var expected: SessionFocus

    func inputAfterVisiting(_ space: UInt64) -> SessionInput {
        space == expected.space ? input : input.afterSpaceShortcut()
    }

    static let interrupted = AgentError("session_interrupted", "Cambió el foco o se detectó actividad. Cancela la sesión.")
    func permits(_ current: SessionFocus, input: SessionInput) -> Bool {
        self.input == input && expected.matches(current)
    }

    enum Request: Codable {
        case begin(SessionFocus, SessionInput)
        case check(UUID)
        case advance(UUID, SessionFocus, SessionFocus)
        case close(UUID)
    }

    // Only the manager owns session state. Orphaned sessions cannot trigger actions.
    @MainActor private static var sessions: [UUID: Self] = [:]

    @MainActor static func handle(_ request: Request) throws -> Self {
        let now = ProcessInfo.processInfo.systemUptime
        sessions = sessions.filter { now - $0.value.started < 900 }
        func lookup(_ id: UUID) throws -> Self {
            guard let value = sessions[id] else {
                throw AgentError("session_expired", "La sesión caducó o ya se cerró.")
            }
            return value
        }
        switch request {
        case let .begin(focus, input):
            guard sessions.count < 32, let origin = focus.window,
                  focus.matches(try .current()), input == .current() else { throw interrupted }
            let value = Self(id: UUID(), origin: origin, input: input, started: now, expected: focus)
            sessions[value.id] = value
            return value
        case .check(let id):
            let value = try lookup(id)
            guard value.permits(try .current(), input: .current()) else { throw interrupted }
            return value
        case let .advance(id, previous, destination):
            var value = try lookup(id)
            let expectedInput = value.inputAfterVisiting(destination.space)
            guard value.expected.matches(previous), destination.matches(try .current()),
                  expectedInput == .current() else { throw interrupted }
            value.input = expectedInput
            value.expected = destination
            sessions[id] = value
            return value
        case .close(let id):
            let value = try lookup(id)
            sessions[id] = nil
            return value
        }
    }
}

extension AgentCLI {
    struct SessionResult: Codable {
        let status: String
        var session: UUID?
        var spaceNumber: Int?
        var focused: UInt32?
        var reason: String?
    }

    static func sessionCommand(_ args: [String]) throws {
        if args == ["session", "begin"] {
            let input = SessionInput.current()
            let space = try target(nil)
            let confirmation = try settled(space: space)
            let focus = try SessionFocus.current()
            guard let window = focus.window, window.id == confirmation.focused, focus.space == space.id else {
                throw AgentError("no_origin", "Enfoca una ventana antes de iniciar la sesión.")
            }
            let session = try ActionPort.session(.begin(focus, input))
            try emit(SessionResult(status: "started", session: session.id, spaceNumber: space.number, focused: window.id))
            return
        }
        guard args.count >= 3, let id = UUID(uuidString: args[2]) else { throw AgentError.usage }
        switch args[1] {
        case "run" where args.count >= 5 && ["focus", "ensure-visible", "navigate"].contains(args[3]):
            let session = try ActionPort.session(.check(id))
            try navigation(Array(args.dropFirst(3)), session: session)
        case "cancel" where args.count == 3:
            _ = try ActionPort.session(.close(id))
            try emit(SessionResult(status: "cancelled"))
        case "end" where args.count == 3:
            let session = try ActionPort.session(.close(id))
            do {
                try emit(restore(session))
            } catch let error as AgentError {
                try emit(SessionResult(status: "skipped", reason: error.error))
            }
        default: throw AgentError.usage
        }
    }

    private static func restore(_ session: AgentSession) throws -> SessionResult {
        let origin = session.origin
        guard let space = SpaceInfo.list().first(where: { $0.id == origin.space }),
              let record = try index(space).records[origin.id], origin.matches(record) else {
            return SessionResult(status: "skipped", reason: "origin_unavailable")
        }
        try checkSession(session)
        if space.current && session.expected.window?.id == origin.id {
            _ = try settled(space: space, expected: origin)
            try checkSession(session)
            return SessionResult(status: "unchanged", spaceNumber: space.number, focused: origin.id)
        }
        let current = try visit(space, session: session)
        try focusRecord(record, on: current, session: session)
        _ = try settled(space: current, expected: origin)
        return SessionResult(status: "restored", spaceNumber: current.number, focused: origin.id)
    }

    static func checkSession(_ session: AgentSession?) throws {
        guard let session else { return }
        guard session.permits(try .current(), input: .current()), NSEvent.pressedMouseButtons == 0
        else { throw AgentSession.interrupted }
    }

    static func focusRecord(_ record: SavedWindow, on current: SpaceInfo, session: AgentSession?) throws {
        guard Desktop.currentID() == current.id else { throw AgentError.changed }
        let requiredInput = session?.inputAfterVisiting(current.id)
        if let session {
            if session.expected.space == current.id { try checkSession(session) }
            guard requiredInput == SessionInput.current() else { throw AgentSession.interrupted }
        }
        _ = try ActionPort.send(WindowAction(space: current.id, current: true, operation: .focus(record.id),
                                            targets: [record], sessionInput: requiredInput))
    }

    static func advance(_ session: AgentSession?, _ confirmation: Confirmation, on current: SpaceInfo) throws {
        guard let session else { return }
        let destination = try SessionFocus.current()
        guard destination.space == current.id && destination.window?.id == confirmation.focused else {
            throw AgentSession.interrupted
        }
        _ = try ActionPort.session(.advance(session.id, session.expected, destination))
    }
}
