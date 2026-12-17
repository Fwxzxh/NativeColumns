import AppKit
import Columns

extension AgentError {
    static let changed = AgentError("space_changed", "El escritorio cambió durante la consulta.")
}

extension AgentCLI {
    static func target(_ value: String?) throws -> SpaceInfo {
        let spaces = SpaceInfo.list()
        guard !spaces.isEmpty else {
            throw AgentError("desktop_unavailable", "Se requiere un escritorio normal con un monitor.")
        }
        if let value, value != "current" {
            guard let n = Int(value), n > 0 else { throw AgentError.usage }
            guard let info = spaces.first(where: { $0.number == n }) else {
                throw AgentError("space_not_found", "No existe el escritorio \(n). Consulta --config show.")
            }
            return info
        }
        guard let current = spaces.first(where: \.current) else { throw AgentError.changed }
        return current
    }

    static func journal() throws -> Journal {
        let file = Configuration.directory.appendingPathComponent("frames.json")
        return FileManager.default.fileExists(atPath: file.path)
            ? try JSONDecoder().decode(Journal.self, from: Data(contentsOf: file)) : Journal()
    }

    static func showLayout(_ info: SpaceInfo) throws {
        let report: LayoutState.Report
        if info.current {
            let state = try LayoutPort.current()
            guard state.space == info.id else { throw AgentError.changed }
            report = state.report(info: info, mode: state.strip == nil ? .floating : .tiling,
                                  source: "live", focused: Window.focusedID())
        } else {
            let mode = try Configuration.load().modes[info.key] ?? .floating
            guard let active = Desktop.current() else { throw AgentError.changed }
            let desktop = Desktop(id: info.id, area: active.area)
            let snapshot = mode == .tiling ? try journal().snapshots?[info.id] : nil
            let records = try Window.inventory(desktop).map { $0.1 }
            let strip = snapshot?.survivingLayout(records)
            let members = Set(strip?.order ?? [])
            let frames = Dictionary(uniqueKeysWithValues: records.filter { members.contains($0.id) }.map { ($0.id, $0.frame) })
            let state = LayoutState(space: info.id, strip: strip, frames: frames)
            report = state.report(info: info, mode: mode, source: snapshot == nil ? "configuration" : "snapshot",
                                  lastFocused: snapshot?.lastFocused.flatMap { members.contains($0) ? $0 : nil })
        }
        guard SpaceInfo.list().contains(info) else { throw AgentError.changed }
        try emit(report)
    }

    struct Report: Encodable {
        let id: UInt32
        let app: String
        let bundle: String
        let pid: pid_t
        let space: UInt64
        let spaceNumber: Int
        let current: Bool
        let focused: Bool
        let title: String?
        let type: WindowRule.Scope?
        let role, subrole: String?
        let movable, resizable: Bool?
        let modal: Bool?
        let x, y, width, height: CGFloat
        let desktopMode: LayoutMode
        let mode, source, reason: String
        let ruleID: UUID?
        let initialWidth: Int?
        let classification: String

        @MainActor init(_ owner: NSRunningApplication, _ record: SavedWindow, _ ax: AXUIElement?,
                        _ facts: WindowFacts, _ decision: Decision, info: SpaceInfo, manual: Bool, saved: Bool,
                        desktopMode: LayoutMode, focus: UInt32?, titles: Bool) {
            id = record.id
            pid = record.pid
            app = owner.localizedName ?? facts.bundle
            bundle = facts.bundle
            space = record.space
            spaceNumber = info.number
            current = info.current
            focused = focus == id
            title = titles ? ax.flatMap { attribute($0, kAXTitleAttribute) as? String } : nil
            type = ax == nil ? nil : WindowRules.scope(for: facts)
            role = facts.role
            subrole = facts.subrole
            movable = facts.movable
            resizable = facts.resizable
            modal = ax == nil ? nil : facts.modal
            let frame = record.frame
            (x, y, width, height) = (frame.minX, frame.minY, frame.width, frame.height)
            self.desktopMode = desktopMode
            ruleID = decision.ruleID
            initialWidth = decision.initialWidth
            classification = decision.reason
            if decision.mode == .deferred && saved && !info.current && desktopMode == .tiling && !manual {
                mode = "tiling"
                source = "snapshot"
                reason = "Columna guardada · faltan datos de Accesibilidad"
            } else if decision.mode == .ignored || decision.mode == .deferred {
                mode = decision.mode == .ignored ? "ignored" : "deferred"
                source = "builtin"
                reason = decision.reason
            } else if desktopMode == .floating {
                mode = "floating"
                source = "desktop"
                reason = "Escritorio flotante"
            } else if manual {
                mode = "floating"
                source = "manual"
                reason = "Excepción de esta ventana"
            } else {
                mode = decision.mode == .tiled ? "tiling" : "floating"
                source = decision.ruleID == nil ? "builtin" : "rule"
                reason = decision.reason
            }
        }
    }

    static func reports(titles: Bool, requested: SpaceInfo? = nil, space: UInt64? = nil, only ids: Set<UInt32>? = nil) throws -> [Report] {
        guard AXIsProcessTrusted() else { throw AgentError("accessibility_required", "Falta Accesibilidad.") }
        let info = try requested ?? target(nil)
        guard let active = Desktop.current() else { throw AgentError.changed }
        let desktop = Desktop(id: info.id, area: active.area)
        if let space, desktop.id != space { throw AgentError.changed }
        let config = try Configuration.load()
        Window.rules = config.rules ?? []
        Window.gaps = config.gaps
        let journal = try journal()
        Window.originalSize = { id, app in
            journal.entries.first { $0.id == id && $0.pid == app.processIdentifier && $0.launch == app.launchDate }?.frame.size
        }
        let focus = info.current ? Window.focusedID() : nil
        var result: [Report] = []
        func append(_ app: NSRunningApplication, _ record: SavedWindow, _ ax: AXUIElement?,
                    _ facts: WindowFacts, _ decision: Decision) {
            result.append(Report(app, record, ax, facts, decision, info: info,
                manual: journal.exceptions?.contains { $0.matches(record) } == true,
                saved: !info.current && journal.snapshots?[info.id]?.contains(record) == true,
                desktopMode: config.modes[info.key] ?? .floating, focus: focus, titles: titles))
        }
        if info.current {
            _ = Window.scan(desktop, only: ids, inspect: { window, facts, decision in
                append(window.app, window.record, window.ax, facts, decision)
            })
        } else {
            var cache: [pid_t: [UInt32: AXUIElement]] = [:]
            for (app, record) in try Window.inventory(desktop) {
                if cache[record.pid] == nil { cache[record.pid] = Window.elements(record.pid) }
                let ax = cache[record.pid]?[record.id]
                var facts = WindowFacts(app.bundleIdentifier ?? "")
                let decision = Window.decision(app, ax, layer: 0, area: desktop.area,
                    size: record.frame.size, id: record.id, inspect: { facts = $0 })
                append(app, record, ax, facts, decision)
            }
        }
        guard Desktop.currentID() == active.id, SpaceInfo.list().contains(info) else { throw AgentError.changed }
        return result
    }

    static func selected(_ raw: String?, titles: Bool) throws -> Report {
        let id = raw.flatMap(UInt32.init)
        if raw != nil && id == nil { throw AgentError.usage }
        guard let window = try reports(titles: titles).first(where: { row in
            id.map { row.id == $0 } ?? row.focused
        }) else { throw AgentError("window_not_found", "Consulta windows list para elegir una ventana visible.") }
        if id == nil && Window.focusedID() != window.id {
            throw AgentError("focus_changed", "El foco cambió durante la consulta.")
        }
        return window
    }

    static func inspect(_ args: [String]) throws {
        let allowed: Set<String> = switch args[1] {
        case "watch": ["--app", "--bundle", "--titles", "--next", "--timeout"]
        case "list": ["--app", "--bundle", "--titles", "--space"]
        case "focused": ["--titles"]
        default: ["--id", "--titles"]
        }
        let options = try AgentOptions(args.dropFirst(2), allowed: allowed)
        let titles = options["--titles"] != nil
        let bundle = try resolve(options)
        if args[1] == "list" {
            try emit(reports(titles: titles, requested: target(options["--space"])).filter { bundle == nil || $0.bundle == bundle })
        } else if args[1] == "watch" {
            guard let seconds = Int(options["--timeout"] ?? "60"), (1...600).contains(seconds) else {
                throw AgentError.usage
            }
            try watch(bundle: bundle, titles: titles, seconds: seconds, once: options["--next"] != nil)
        } else { try emit(selected(options["--id"], titles: titles)) }
    }

    static func watch(bundle: String?, titles: Bool, seconds: Int, once: Bool) throws {
        guard AXIsProcessTrusted() else { throw AgentError("accessibility_required", "Falta Accesibilidad.") }
        guard let space = Desktop.currentID(), var seen = Window.visibleIDs(includingOffscreen: true) else {
            throw AgentError("desktop_unavailable", "No se pudo leer el escritorio actual.")
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        var count = 0
        while ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.15)
            guard space == Desktop.currentID() else { throw AgentError.changed }
            guard let visible = Window.visibleIDs(), !visible.isSubset(of: seen) else { continue }
            let rows = try reports(titles: titles, space: space, only: visible.subtracting(seen))
            for row in rows where row.mode != "deferred" && seen.insert(row.id).inserted {
                guard bundle == nil || bundle == row.bundle else { continue }
                try emit(row)
                if once { return }
                count += 1
            }
        }
        if count == 0 { throw AgentError("timeout", "No se detectaron ventanas nuevas en el plazo indicado.") }
    }
}
