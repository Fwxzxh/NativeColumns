import Foundation
import Columns

// Both front ends use the installed binary's existing validation, identity
// checks and settlement logic. No shell, arbitrary commands or network sockets.
enum LocalCLI {
    struct Reply: Sendable {
        let data: Data
        let ok: Bool
        var message: String {
            (try? JSONDecoder().decode([String:String].self, from: data))?["message"] ?? "No se pudo completar la operación."
        }
    }

    static func run(_ arguments: [String]) throws -> Reply {
        let process = Process()
        process.executableURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Reply(data: data, ok: process.terminationStatus == 0)
    }
}

struct AgentServer {
    typealias Object = [String: Any]
    private var initialized = false
    private var ready = false
    private var structured = false
    private let readOnly: Bool

    init(readOnly: Bool) { self.readOnly = readOnly }

    private struct Tool {
        let name, description: String
        let fields: Object
        let required: [String]
        let mutatingTool: Bool

        var schema: Object {
            ["name": name, "description": description,
             "inputSchema": ["type": "object", "properties": fields, "required": required, "additionalProperties": false] as Object,
             "annotations": ["readOnlyHint": !mutatingTool, "destructiveHint": false, "openWorldHint": false]]
        }
    }

    private var tools: [Tool] {
        let positive: Object = ["type": "integer", "minimum": 1, "maximum": 4294967295]
        let token: Object = ["type":"string", "format":"uuid", "description":"Session ID returned by session_begin. Pass it with every navigation action in this task."]
        let fields = Object(uniqueKeysWithValues: LiveSettings.fields.map { key in
            let choices: [String]?
            switch key {
            case "accent": choices = LiveSettings.colors.keys.sorted()
            case "focusCurve": choices = ["follow","native","smooth","spring"]
            case "style": choices = LiveSettings.styles.keys.sorted()
            case "mode": choices = ["serial","parallel","adaptive","async"]
            default: choices = LiveSettings.flags.contains(key) ? ["true","false"] : nil
            }
            var field: Object = ["type":"string"]
            if let choices { field["enum"] = choices }
            if let range = LiveSettings.ranges[key] { field["description"] = "Integer \(range.lowerBound)...\(range.upperBound)" }
            if key == "speed" { field["description"] = "0.5...1.5" }
            if key == "braking" { field["description"] = "0.32...0.95" }
            return (key, field)
        })
        let command: Object = ["type":"string", "enum": Shortcut.all.map(\.name)]
        return [
            Tool(name: "appearance_show", description: "Read live appearance, motion and menu timing settings as strings.",
                 fields: [:], required: [], mutatingTool: false),
            Tool(name: "appearance_set", description: "Persist one or more appearance and motion values as strings. Validate the entire patch before applying it.",
                 fields: fields, required: [], mutatingTool: true),
            Tool(name: "shortcuts_show", description: "List NativeColumns commands, active bindings, defaults and conflicts.",
                 fields: [:], required: [], mutatingTool: false),
            Tool(name: "shortcut_set", description: "Persist one keyboard shortcut. Modifiers ctrl, alt, shift, cmd and an ANSI key, e.g. ctrl+alt+k.",
                 fields: ["command":command, "binding":["type":"string"]], required: ["command","binding"], mutatingTool: true),
            Tool(name: "shortcut_reset", description: "Restore one NativeColumns shortcut to its default binding.",
                 fields: ["command":command], required: ["command"], mutatingTool: true),
            Tool(name: "session_begin", description: "Remember the current desktop and focused window/tab for 15 minutes. Pass the returned session to all navigation calls, then session_end or session_cancel.",
                 fields: [:], required: [], mutatingTool: true),
            Tool(name: "session_end", description: "Close this session and restore its original focus unless interrupted. Check status and reason. Do not retry a skipped restore.",
                 fields: ["session":token], required: ["session"], mutatingTool: true),
            Tool(name: "session_cancel", description: "Close the session without changing focus.",
                 fields: ["session":token], required: ["session"], mutatingTool: true),
            Tool(name: "context", description: "Start here for compact window IDs, focus, columns, tabs and visibility. Defaults to current desktop. Supply apps (name or bundle substrings) OR id to search all desktops, optionally restricted by space. Focus first, limit 8 by default. Check truncated. No coordinates.",
                 fields: ["apps": ["type":"array", "items":["type":"string", "minLength":1] as Object,
                                   "minItems":1, "maxItems":16] as Object,
                          "id":positive, "space":positive,
                          "limit":["type":"integer","minimum":1,"maximum":50] as Object],
                 required: [], mutatingTool: false),
            Tool(name: "overview", description: "List desktops, columns, tabs, visible regions and window IDs. Optional Mission Control number.",
                 fields: ["space":positive], required: [], mutatingTool: false),
            Tool(name: "find", description: "Find windows by app name or bundle substring. No page titles.",
                 fields: ["query":["type":"string","minLength":1] as Object,"space":positive], required: ["query"], mutatingTool: false),
            Tool(name: "wait_settled", description: "Wait for stable focus and window geometry. Timeout in seconds (1–30).",
                 fields: ["timeout":["type":"integer","minimum":1,"maximum":30] as Object], required: [], mutatingTool: false),
            Tool(name: "ensure_visible", description: "Focus a window by ID, switching desktops or tabs if needed. Verify stable geometry and an exposed point by accessibility hit testing. Partial visibility is possible. Never clicks. Inspect the intended control before interacting.",
                 fields: ["id":positive,"space":positive,"session":token], required: ["id"], mutatingTool: true),
            Tool(name: "focus", description: "Focus a window ID from overview or find. May switch desktops. Waits for confirmation.",
                 fields: ["id":positive,"space":positive,"session":token], required: ["id"], mutatingTool: true),
            Tool(name: "visit_space", description: "Switch to a numbered Mission Control desktop.",
                 fields: ["space":positive,"session":token], required: ["space"], mutatingTool: true),
            Tool(name: "navigate", description: "Navigate columns, rows or tabs relative to the focused window.",
                 fields: ["session":token,"direction":["type":"string","enum":NavigationStep.allCases.map(\.rawValue)] as Object],
                 required: ["direction"], mutatingTool: true)
        ].filter { !readOnly || !$0.mutatingTool }
    }

    func arguments(_ name: String, _ input: Object) -> [String]? {
        guard let tool = tools.first(where: { $0.name == name }),
              Set(input.keys).isSubset(of: tool.fields.keys), tool.required.allSatisfy({ input[$0] != nil }) else { return nil }
        switch name {
        case "appearance_show": return ["appearance","show"]
        case "shortcuts_show": return ["shortcuts","show"]
        case "appearance_set":
            guard let patch = input as? [String:String], !patch.isEmpty,
                  (try? LiveSettings.validate(patch)) != nil else { return nil }
            return ["appearance","set"] + patch.keys.sorted().map { "\($0)=\(patch[$0]!)" }
        case "shortcut_set", "shortcut_reset":
            guard let raw = input["command"] as? String,
                  let key = Shortcut.all.first(where: { $0.name == raw }) else { return nil }
            if name == "shortcut_reset" { return ["shortcuts","reset",raw] }
            guard let binding = input["binding"] as? String, binding.utf8.count <= 64,
                  (try? Shortcut(command: key.command, binding: binding)) != nil else { return nil }
            return ["shortcuts","set",raw,binding]
        default: break
        }
        var values = [String:String]()
        var apps: [String] = []
        for (key, value) in input {
            if key == "session" {
                guard let raw = value as? String, let id = UUID(uuidString: raw) else { return nil }
                values[key] = id.uuidString
                continue
            }
            if key == "apps" {
                guard let terms = value as? [String], (1...16).contains(terms.count),
                      input["id"] == nil, terms.allSatisfy(ContextFilter.validApp) else { return nil }
                apps = terms
                continue
            }
            if key == "direction" || key == "query" {
                guard let text = value as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      text.utf8.count <= 512, !text.hasPrefix("--"), !text.contains("\0") else { return nil }
                if key == "direction" && NavigationStep(rawValue: text) == nil { return nil }
                values[key] = text
            } else {
                guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                      let integer = UInt32(exactly: n.doubleValue), integer > 0,
                      key != "timeout" || integer <= 30, key != "limit" || integer <= 50 else { return nil }
                values[key] = String(integer)
            }
        }
        let space = values["space"].map { ["--space",$0] } ?? []
        let run = values["session"].map { ["session", "run", $0] } ?? []
        switch name {
        case "session_begin": return ["session", "begin"]
        case "session_end": return ["session", "end", values["session"]!]
        case "session_cancel": return ["session", "cancel", values["session"]!]
        case "context":
            let target = values["id"].map { ["--id", $0] } ?? apps
            let limit = values["limit"].map { ["--limit", $0] } ?? []
            return ["context"] + target + space + limit
        case "overview": return ["overview"] + space
        case "find": return ["find",values["query"]!] + space
        case "ensure_visible": return run + ["ensure-visible","--id",values["id"]!] + space
        case "focus": return run + ["focus","--id",values["id"]!] + space
        case "visit_space": return run + ["focus"] + space
        case "navigate": return run + ["navigate",values["direction"]!]
        case "wait_settled": return ["wait","--settled","--timeout",values["timeout"] ?? "4"]
        default: return nil
        }
    }

    mutating func respond(_ data: Data) -> Object? {
        var id: Any = NSNull()
        func error(_ code: Int, _ message: String) -> Object {
            ["jsonrpc":"2.0","id":id,"error":["code":code,"message":message] as Object]
        }
        func result(_ value: Object) -> Object { ["jsonrpc":"2.0","id":id,"result":value] }
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else {
            return error(-32700,"Parse error")
        }
        guard let request = raw as? Object, request["jsonrpc"] as? String == "2.0",
              let method = request["method"] as? String else { return error(-32600,"Invalid request") }
        guard let token = request["id"] else {
            if method == "notifications/initialized" && initialized { ready = true }
            return nil
        }
        guard token is String || (token is NSNumber && CFGetTypeID(token as CFTypeRef) != CFBooleanGetTypeID()) else {
            return error(-32600,"Invalid ID")
        }
        id = token
        if method == "ping" { return result([:]) }
        if method == "initialize" {
            guard !initialized, let params = request["params"] as? Object, let version = params["protocolVersion"] as? String
            else { return error(-32602,"Invalid initialization") }
            initialized = true
            let versions = ["2025-11-25","2025-06-18","2025-03-26","2024-11-05"]
            let negotiated = versions.contains(version) ? version : versions[0]
            structured = ["2025-11-25", "2025-06-18"].contains(negotiated)
            return result(["protocolVersion": negotiated,
                           "capabilities":["tools":Object()],
                           "serverInfo":["name":"nativecolumns","version":Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"]])
        }
        guard ready else { return error(-32002,"Not initialized") }
        if method == "tools/list" { return result(["tools":tools.map(\.schema)]) }
        guard method == "tools/call" else { return error(-32601,"Method not found") }
        guard let params = request["params"] as? Object, let name = params["name"] as? String,
              let input = (params["arguments"] ?? Object()) as? Object,
              let args = arguments(name, input) else { return error(-32602,"Unknown tool or invalid arguments") }
        do {
            let reply = try LocalCLI.run(args)
            return result(Self.payload(reply, tool: name, structured: structured))
        } catch {
            return result(["content":[["type":"text","text":"NativeColumns CLI unavailable"]],"isError":true])
        }
    }

    // Preserve the CLI JSON for text clients. MCP structured results must be objects.
    static func payload(_ reply: LocalCLI.Reply, tool: String, structured: Bool) -> Object {
        let text = String(decoding: reply.data, as: UTF8.self)
        var output: Object = ["content": [["type": "text", "text": text]], "isError": !reply.ok]
        guard structured, reply.ok, let value = try? JSONSerialization.jsonObject(with: reply.data)
        else { return output }
        if let rows = value as? [Object] {
            output["structuredContent"] = [tool == "overview" ? "spaces" : "windows": rows]
        } else if let object = value as? Object {
            output["structuredContent"] = object
        }
        return output
    }

    mutating func run() -> Never {
        while let line = readLine() {
            if let reply = respond(Data(line.utf8)), var data = try? JSONSerialization.data(withJSONObject: reply) {
                data.append(10)
                FileHandle.standardOutput.write(data)
            }
        }
        exit(0)
    }
}
