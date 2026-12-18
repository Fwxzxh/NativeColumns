import AppKit
import Columns

extension AgentCLI {
    static let actionHelp = [
        "windows focus|float|tile --id ID",
        "windows move --id ID --to N [--space N]",
        "layout group --id ID --with ID --style tabs|rows [--space N]",
        "layout split --id ID --side left|right [--space N]",
        "layout swap --id ID --with ID [--space N]",
        "layout pair --id LEFT --with RIGHT --width 5..95 [--space N]",
        "layout width --id ID --width 5..95|100 [--space N]",
        "layout balance [--space N]"
    ]

    static func action(_ args: [String]) throws {
        let command = args.prefix(2).joined(separator: " ")
        let allowed: Set<String> = switch command {
        case "windows focus", "windows float", "windows tile": ["--id"]
        case "windows move": ["--id", "--to", "--space"]
        case "layout group": ["--id", "--with", "--style", "--space"]
        case "layout split": ["--id", "--side", "--space"]
        case "layout swap": ["--id", "--with", "--space"]
        case "layout pair": ["--id", "--with", "--width", "--space"]
        case "layout width": ["--id", "--width", "--space"]
        case "layout balance": ["--space"]
        default: throw AgentError.usage
        }
        let options = try AgentOptions(args.dropFirst(2), allowed: allowed)
        func number(_ key: String) throws -> UInt32 {
            guard let value = options[key].flatMap(UInt32.init), value > 0 else { throw AgentError.usage }
            return value
        }
        let op: WindowAction.Operation
        switch command {
        case "windows focus": op = .focus(try number("--id"))
        case "windows float", "windows tile": op = .floating(try number("--id"), command == "windows float")
        case "windows move":
            let destination = try target(String(number("--to")))
            op = .move(try number("--id"), destination: destination.id)
        case "layout group":
            guard let style = options["--style"], ["tabs","rows"].contains(style) else { throw AgentError.usage }
            op = .arrange(try .group(number("--id"), number("--with"), tabs: style == "tabs"))
        case "layout split":
            guard let side = options["--side"], ["left","right"].contains(side) else { throw AgentError.usage }
            op = .arrange(try .split(number("--id"), left: side == "left"))
        case "layout swap": op = .arrange(try .swap(number("--id"), number("--with")))
        case "layout width", "layout pair":
            let width = try Int(number("--width"))
            guard (5...95).contains(width) || (command == "layout width" && width == 100) else {
                throw AgentError.usage
            }
            let id = try number("--id")
            if command == "layout pair" { op = .arrange(try .pair(id, number("--with"), width: width)) }
            else { op = .arrange(.width(id, percent: width)) }
        default: op = .arrange(.balance)
        }
        guard Set(op.ids).count == op.ids.count else { throw AgentError.usage }
        let info = try target(options["--space"])
        guard let active = Desktop.current() else { throw AgentError.changed }
        let desktop = Desktop(id: info.id, area: active.area)
        let records = try Window.inventory(desktop).map { $0.1 }.filter { op.ids.contains($0.id) }
        guard records.count == op.ids.count else {
            throw AgentError("window_not_found", "Comprueba los IDs con windows list --space \(info.number).")
        }
        let request = WindowAction(space: info.id, current: info.current, operation: op, targets: records)
        let reply = try ActionPort.send(request)
        var status = reply.status
        if case let .move(id, destination) = op {
            let target = Desktop(id: destination, area: desktop.area)
            // Mission Control opens, drags and closes asynchronously on macOS 27.
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            while !target.contains(id) && ContinuousClock.now < deadline { Thread.sleep(forTimeInterval: 0.05) }
            guard target.contains(id) else { throw AgentError("unconfirmed", "No se confirmó el destino en macOS.") }
            status = "moved"
        } else if case let .focus(id) = op {
            let deadline = ContinuousClock.now.advanced(by: .seconds(1))
            while Window.focusedID() != id && ContinuousClock.now < deadline { Thread.sleep(forTimeInterval: 0.05) }
            guard Window.focusedID() == id else { throw AgentError("unconfirmed", "No se confirmó el foco.") }
            status = "focused"
        }
        struct Output: Encodable {
            let status, command: String
            let spaceNumber: Int
            let ids: [UInt32]
            let destination: String?
        }
        try emit(Output(status: status, command: command, spaceNumber: info.number, ids: op.ids, destination: options["--to"]))
    }
}
