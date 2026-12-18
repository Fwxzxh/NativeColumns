import AppKit
import Columns

extension AgentCLI {
    struct Observation: Codable, Sendable {
        let time: Double
        let spaceNumber: Int?
        let active: Bool?
        let focus: String
        let focused: UInt32?
        let order: ZOrder

        func matches(_ other: Self) -> Bool {
            spaceNumber == other.spaceNumber && active == other.active && focus == other.focus
                && focused == other.focused && order.windows == other.order.windows
        }
    }

    static func observeOrder(_ bundle: String, previous: [UInt32]) throws -> Observation {
        try sampleOrder(bundle, pids: Set(NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
            .map(\.processIdentifier)), space: SpaceInfo.list().first(where: \.current)?.number, previous: previous)
    }

    // The CLI can spend the entire capture in a synchronous loop. Query AX
    // directly instead of relying on cached NSWorkspace activation notifications.
    nonisolated static func focusedPID() -> pid_t? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        guard let app = attribute(system, kAXFocusedApplicationAttribute),
              CFGetTypeID(app) == AXUIElementGetTypeID() else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(app as! AXUIElement, &pid) == .success, pid > 0 else { return nil }
        return pid
    }

    nonisolated static func sampleOrder(_ bundle: String, pids: Set<pid_t>, space: Int?,
                                        previous: [UInt32]) throws -> Observation {
        let time = CACurrentMediaTime()
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]] else { throw AgentError("windows_unavailable", "No se pudo leer WindowServer.") }
        let windows: [(UInt32, Int, CGRect)] = rows.compactMap { row in
            guard let pid = row["kCGWindowOwnerPID"] as? pid_t, pids.contains(pid),
                  let id = row["kCGWindowNumber"] as? UInt32, let layer = row["kCGWindowLayer"] as? Int,
                  let bounds = row["kCGWindowBounds"] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), !rect.isEmpty,
                  (row["kCGWindowAlpha"] as? Double ?? 1) > 0 else { return nil }
            return (id, layer, rect)
        }
        let pid = focusedPID()
        let active = pid.map(pids.contains)
        var focused: UInt32?
        var focus = pid == nil ? "unavailable" : "inactive"
        if let pid, active == true {
            switch Window.focusReading(pid: pid) {
            case .missing: focus = "missing"
            case .unavailable: focus = "unavailable"
            case .window(let id):
                if windows.contains(where: { $0.0 == id }) { focused = id; focus = "window" }
                else { focus = "outsideSample" }
            }
        }
        return Observation(time: time, spaceNumber: space,
                           active: active, focus: focus, focused: focused,
                           order: ZOrder(bundle: bundle, rows: windows, previous: previous))
    }

    static func zorder(_ args: [String]) throws {
        let watching = args[1] == "watch"
        let options = try AgentOptions(args.dropFirst(2), allowed: watching
            ? ["--app", "--bundle", "--seconds"] : ["--app", "--bundle"])
        guard let seconds = Int(options["--seconds"] ?? "60"), (1...300).contains(seconds),
              let bundle = try resolve(options), !bundle.isEmpty else { throw AgentError.usage }
        guard watching else { try emit(observeOrder(bundle, previous: [])); return }
        let id = UUID()
        let manager = Diagnostics.manager
        if manager != nil {
            let reply = try ActionPort.trace(.init(id: id, bundle: bundle, seconds: seconds))
            guard reply.status == "recording" else { throw AgentError("trace_busy", "Ya hay una captura activa.") }
        }
        var closed = false
        func finish() -> TraceReply {
            closed = true
            guard let manager else { return TraceReply(status: Diagnostics.manager == nil ? "absent" : "changed") }
            guard !manager.isTerminated,
                  let reply = try? ActionPort.trace(.init(id: id, bundle: bundle, seconds: 0)) else {
                return TraceReply(status: "lost")
            }
            return reply
        }
        defer { if !closed { _ = finish() } }
        let start = CACurrentMediaTime()
        var snapshots: [Observation] = []
        var polls = 0, dropped = 0
        repeat {
            let previous = snapshots.last?.order.windows.map(\.id) ?? []
            let sample = try autoreleasepool { try observeOrder(bundle, previous: previous) }
            polls += 1
            if snapshots.last?.matches(sample) != true {
                if snapshots.count == 1024 { snapshots.removeFirst(); dropped += 1 }
                snapshots.append(sample)
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025))
        } while CACurrentMediaTime() - start < Double(seconds)
        struct Report: Encodable {
            let bundle: String
            let start, end: Double
            let polls, dropped: Int
            let observations: [Observation]
            let manager: TraceReply
        }
        try emit(Report(bundle: bundle, start: start, end: CACurrentMediaTime(), polls: polls,
                        dropped: dropped, observations: snapshots, manager: finish()))
    }
}
