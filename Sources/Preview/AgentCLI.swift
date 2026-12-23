import AppKit
import Columns

struct AgentError: Error, Encodable {
    let error: String
    let message: String
    init(_ error: String, _ message: String) { self.error = error; self.message = message }
    static let usage = AgentError("invalid_arguments", "Argumentos no válidos. Consulta --help.")
}

struct AgentOptions {
    var values: [String: String] = [:]
    subscript(_ flag: String) -> String? { values[flag] }

    init(_ args: ArraySlice<String>, allowed: Set<String>) throws {
        var rest = args
        while let key = rest.popFirst() {
            guard allowed.contains(key), values[key] == nil else { throw AgentError.usage }
            if ["--focused", "--titles", "--next"].contains(key) { values[key] = "true" }
            else {
                guard let value = rest.popFirst(), !value.hasPrefix("--"),
                      !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AgentError.usage }
                values[key] = value
            }
        }
    }
}

@MainActor enum AgentCLI {
    static let help = actionHelp + navigationHelp + [
        "zorder auto show|clear|on|off",
        "session begin", "session run UUID focus|ensure-visible|navigate ...", "session end|cancel UUID",
        "scratchpad show|hide|toggle|assign|next|arrange|status", "scratchpad add ID", "navigator show|hide", "mcp [--read-only]",
        "zorder show (--app NAME|--bundle ID)", "zorder watch (--app NAME|--bundle ID) [--seconds 1..300]",
        "appearance show|set KEY=VALUE ...", "shortcuts show|set COMMAND CHORD|reset COMMAND",
        "motion show|serial|parallel|adaptive|async",
        "telemetry show|frames|reset", "telemetry sample [--seconds 1..30]",
        "apps list", "layout show [--space current|N]", "windows list [--space current|N] [--app NAME|--bundle ID] [--titles]",
        "windows focused [--titles]", "windows explain [--id NUMBER] [--titles]",
        "windows watch [--app NAME|--bundle ID] [--next] [--timeout 1..600] [--titles]",
        "rules list", "rules explain [--id WINDOW_NUMBER]",
        "rules add (--app NAME|--bundle ID|--focused) --mode tiling|floating [--scope standard|dialog|passkey|title] [--title TEXT] [--width 5..95]",
        "rules update --id UUID [--mode tiling|floating] [--scope SCOPE] [--title TEXT] [--width 5..95|none]",
        "rules remove --id UUID", Configuration.usage
    ]

    static func emit(_ value: some Encodable) throws {
        var data = try JSONEncoder().encode(value)
        data.append(10)
        FileHandle.standardOutput.write(data)
    }

    struct App: Encodable {
        let name: String
        let bundle: String
        let pid: pid_t
    }

    static var apps: [App] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier else { return nil }
            return App(name: app.localizedName ?? id, bundle: id.lowercased(), pid: app.processIdentifier)
        }.sorted { $0.name < $1.name }
    }

    static func resolve(_ options: AgentOptions) throws -> String? {
        if let id = options["--bundle"] {
            guard options["--app"] == nil, !id.contains(where: \.isWhitespace) else { throw AgentError.usage }
            return id.lowercased()
        }
        guard let name = options["--app"]?.lowercased() else { return nil }
        let ids = Set(apps.filter { $0.name.lowercased() == name || $0.bundle == name }.map(\.bundle))
        guard ids.count == 1 else {
            throw AgentError("app_unresolved", "Usa apps list o especifica --bundle para una app cerrada o ambigua.")
        }
        return ids.first
    }

    static func run(_ args: [String]) -> Never {
        do {
            if args.count == 2, args.first == "--navigator-index", let panel = UInt32(args[1]) {
                try emit(index(nil, ignoringPanel: panel).reports)
                exit(0)
            }
            if args.first == "appearance" || args.first == "shortcuts" {
                var data = try ActionPort.settings(SettingsRequest(arguments: args))
                data.append(10)
                FileHandle.standardOutput.write(data)
                exit(0)
            }
            if args.first == "session" { try sessionCommand(args); exit(0) }
            if let group = args.first, ["context","overview","find","focus","ensure-visible","navigate","wait"].contains(group) {
                try navigation(args)
                exit(0)
            }
            let command = args.prefix(2).joined(separator: " ")
            switch command {
            case "scratchpad add":
                guard args.count == 3, let id = UInt32(args[2]), id != 0 else { throw AgentError.usage }
                try emit(ActionPort.terminal(.add, id: id))
            case "scratchpad arrange", "scratchpad assign", "scratchpad next", "scratchpad show", "scratchpad hide", "scratchpad toggle", "scratchpad status":
                guard args.count == 2, let request = Scratchpad.Request(rawValue: args[1]) else { throw AgentError.usage }
                try emit(ActionPort.terminal(request))
            case "navigator show", "navigator hide":
                guard args.count == 2 else { throw AgentError.usage }
                try emit(ActionPort.navigator(args[1] == "show"))
            case "zorder auto":
                guard args.count == 3, let query = AutoQuery(rawValue: args[2]) else { throw AgentError.usage }
                try emit(ActionPort.automatic(query))
            case "zorder show", "zorder watch": try zorder(args)
            case "motion show", "motion serial", "motion parallel", "motion adaptive", "motion async":
                guard args.count == 2, let query = ActionPort.MotionQuery(rawValue: args[1]) else {
                    throw AgentError.usage
                }
                try emit(ActionPort.motion(query))
            case "telemetry show", "telemetry frames", "telemetry reset", "telemetry sample":
                try telemetry(args)
            case "--help": try emit(help)
            case "apps list" where args.count == 2: try emit(apps)
            case "layout show":
                let options = try AgentOptions(args.dropFirst(2), allowed: ["--space"])
                try showLayout(target(options["--space"]))
            case "rules list" where args.count == 2: try emit(Configuration.load().rules ?? [])
            case "rules add", "rules update", "rules remove": try modify(args)
            case "windows focused", "windows explain", "rules explain", "windows list", "windows watch":
                try inspect(args)
            default: try action(args)
            }
            exit(0)
        } catch {
            let failure = error as? AgentError ?? AgentError("operation_failed", error.localizedDescription)
            try? emit(failure)
            exit(2)
        }
    }

    static func modify(_ args: [String]) throws {
        let action = args[1]
        let fields: Set<String> = ["--mode", "--width", "--scope", "--title"]
        let allowed: Set<String> = switch action {
        case "add": fields.union(["--app", "--bundle", "--focused"])
        case "update": fields.union(["--id"])
        default: ["--id"]
        }
        let options = try AgentOptions(args.dropFirst(2), allowed: allowed)
        var target: WindowRule?
        if action == "add" {
            let bundle = try resolve(options)
            guard options["--mode"] != nil else { throw AgentError.usage }
            if options["--focused"] != nil {
                guard bundle == nil else { throw AgentError.usage }
                let window = try selected(nil, titles: false)
                guard let scope = window.type, !window.bundle.isEmpty, window.mode != "ignored", window.mode != "deferred" else {
                    throw AgentError("unsupported_window", "La ventana enfocada no admite reglas.")
                }
                target = WindowRule(bundle: window.bundle, scope: scope)
            } else if let bundle { target = WindowRule(bundle: bundle) }
            else { throw AgentError.usage }
        }
        let config = try Configuration.edit { config in
            var rules = config.rules ?? []
            if action != "add" {
                guard let raw = options["--id"], let id = UUID(uuidString: raw) else { throw AgentError.usage }
                guard let index = rules.firstIndex(where: { $0.id == id }) else {
                    throw AgentError("rule_not_found", "Consulta rules list para obtener el ID actual.")
                }
                if action == "remove" {
                    rules.remove(at: index)
                    config.rules = rules
                    return
                }
                guard options.values.count > 1 else { throw AgentError.usage }
                target = rules[index]
            }
            guard var rule = target else { throw AgentError.usage }
            if let raw = options["--mode"] {
                guard let mode = LayoutMode(rawValue: raw) else { throw AgentError.usage }
                rule.mode = mode
                if mode == .floating { rule.width = nil }
            }
            if let raw = options["--scope"] {
                guard let scope = WindowRule.Scope(rawValue: raw) else { throw AgentError.usage }
                rule.scope = scope
                if scope != .title { rule.text = "" }
            }
            if let text = options["--title"] {
                guard options["--scope"] == nil || rule.scope == .title else { throw AgentError.usage }
                rule.scope = .title
                rule.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let width = options["--width"] {
                if width == "none" { rule.width = nil }
                else if let percent = Int(width) { rule.width = percent }
                else { throw AgentError.usage }
            }
            guard rule.valid else { throw AgentError.usage }
            if let existing = rules.first(where: { $0.id != rule.id && $0.sameTarget(as: rule) }) {
                throw AgentError("duplicate_rule", "Ya existe la regla \(existing.id). Usa rules update.")
            }
            if let index = rules.firstIndex(where: { $0.id == rule.id }) { rules[index] = rule }
            else { rules.append(rule) }
            config.rules = rules
        }
        DistributedNotificationCenter.default().postNotificationName(Configuration.changed, object: nil,
            userInfo: nil, deliverImmediately: true)
        try emit(config.rules ?? [])
    }
}
