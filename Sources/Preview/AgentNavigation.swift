import AppKit
import Carbon.HIToolbox
import Columns

extension AgentCLI {
    static let navigationHelp = [
        "context [APP ... | --id ID] [--space current|N] [--limit 1..50]",
        "overview [--space current|N]", "find QUERY [--space current|N]",
        "ensure-visible --id ID [--space current|N]",
        "focus APP_OR_BUNDLE [--space current|N]", "focus --id ID [--space current|N]",
        "focus --space current|N [--column N [--tab N|--row N]]",
        "navigate left|right|up|down|first|last|previous|next-tab|previous-tab",
        "wait --settled [--timeout 1..30]"
    ]

    static func navigation(_ args: [String], session: AgentSession? = nil) throws {
        switch args[0] {
        case "context": try context(args.dropFirst())
        case "wait":
            guard args.count >= 2, args[1] == "--settled" else { throw AgentError.usage }
            let options = try AgentOptions(args.dropFirst(2), allowed: ["--timeout"])
            guard let timeout = Int(options["--timeout"] ?? "4"), (1...30).contains(timeout) else { throw AgentError.usage }
            try emit(settled(space: target(nil), timeout: timeout))
        case "overview", "find":
            let find = args[0] == "find"
            if find && (args.count < 2 || !validName(args[1])) { throw AgentError.usage }
            let options = try AgentOptions(args.dropFirst(find ? 2 : 1), allowed: ["--space"])
            let list = try index(options["--space"].map { try target($0) }).reports
            if find { try emit(list.flatMap(\.windows).filter { $0.matches(args[1], exact: false) }) }
            else { try emit(list) }
        case "navigate":
            guard args.count == 2, let step = NavigationStep(rawValue: args[1]) else { throw AgentError.usage }
            let space = try target(nil)
            let data = try index(space)
            guard let focused = data.reports.first?.focused,
                  let id = data.state.strip?.destination(step, from: focused),
                  let record = data.records[id] else {
                throw AgentError("no_destination", "No hay destino en esa dirección desde el foco actual.")
            }
            guard Window.focusedID() == focused else { throw AgentError.changed }
            try activate(record, space: space, session: session)
        case "focus", "ensure-visible":
            try focus(Array(args.dropFirst()), ensureVisible: args[0] == "ensure-visible", session: session)
        default: throw AgentError.usage
        }
    }

    private static func validName(_ name: String) -> Bool {
        !name.hasPrefix("--") && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func focus(_ args: [String], ensureVisible: Bool, session: AgentSession?) throws {
        let name = args.first.flatMap { validName($0) ? $0 : nil }
        let options = try AgentOptions(args.dropFirst(name == nil ? 0 : 1),
                                       allowed: ["--space", "--id", "--column", "--tab", "--row"])
        func number(_ flag: String) throws -> Int? {
            guard let raw = options[flag] else { return nil }
            guard let n = Int(raw), n > 0, n <= Int(UInt32.max) else { throw AgentError.usage }
            return n
        }
        let id = try number("--id").map { UInt32($0) }
        let col = try number("--column"), tab = try number("--tab"), row = try number("--row")
        guard [name != nil, id != nil, col != nil].filter({ $0 }).count <= 1,
              tab == nil || row == nil, col != nil || (tab == nil && row == nil) else { throw AgentError.usage }
        if ensureVisible && id == nil { throw AgentError.usage }
        let requested = try options["--space"].map { try target($0) }
        if name == nil, id == nil {
            guard requested != nil || col != nil else { throw AgentError.usage }
            let space = try requested ?? target(nil)
            guard let col else {
                let current = try visit(space, session: session)
                let confirmation = try settled(space: current)
                try advance(session, confirmation, on: current)
                try emit(confirmation)
                return
            }
            let data = try index(space)
            guard let list = data.reports.first, col <= list.columns.count else { throw notFound }
            let group = list.columns[col - 1]
            let destination: UInt32?
            if let pos = tab ?? row {
                guard (tab != nil) == group.tabbed, pos <= group.ids.count else { throw notFound }
                destination = group.ids[pos - 1]
            } else { destination = group.selected }
            guard let destination, let record = data.records[destination] else { throw notFound }
            try activate(record, space: space, address: (col, tab, row), session: session)
            return
        }
        let data = try index(requested)
        let matches = data.reports.flatMap(\.windows).filter { entry in
            name.map { entry.matches($0, exact: true) } ?? (id == entry.id)
        }
        guard let entry = matches.first, let record = data.records[entry.id] else { throw notFound }
        guard matches.count == 1 else {
            throw AgentError("ambiguous_window", "Hay varias coincidencias. Usa find y focus --id ID.")
        }
        let space = try target(String(entry.spaceNumber))
        guard record.space == space.id else { throw AgentError.changed }
        try activate(record, space: space, ensureVisible: ensureVisible, session: session)
    }

    private static var notFound: AgentError {
        AgentError("window_not_found", "Comprueba el destino con overview o find.")
    }

    private static func activate(_ record: SavedWindow, space: SpaceInfo,
                                 address: (Int, Int?, Int?)? = nil, ensureVisible: Bool = false,
                                 session: AgentSession? = nil) throws {
        let current = try visit(space, session: session)
        if let (column, tab, row) = address {
            let live = try LayoutPort.current()
            guard live.space == current.id, live.strip?.window(column: column, tab: tab, row: row) == record.id
            else { throw AgentError("layout_changed", "Cambió la columna o pestaña. Consulta overview.") }
        }
        guard Desktop.currentID() == current.id else { throw AgentError.changed }
        if !ensureVisible || Window.focusedID() != record.id {
            try focusRecord(record, on: current, session: session)
        }
        let confirmation = try settled(space: current, expected: record)
        try advance(session, confirmation, on: current)
        if ensureVisible {
            try emit(verifiedWindow(record, on: current, settledFrame: confirmation.settledFrame))
        } else {
            try emit(confirmation)
        }
    }

    // Only use an explicitly enabled Mission Control binding. Do not guess a
    // shortcut or move the window between spaces to emulate a desktop change.
    static func visit(_ space: SpaceInfo, session: AgentSession?) throws -> SpaceInfo {
        try checkSession(session)
        guard AXIsProcessTrusted() else { throw AgentError("accessibility_required", "Falta Accesibilidad.") }
        guard SpaceInfo.list().contains(space) else { throw AgentError.changed }
        let state = try LayoutPort.current()
        guard state.busy != nil, state.animating != nil else {
            throw AgentError("upgrade_required", "Abre NativeColumns 0.44 o posterior.")
        }
        guard (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool != true
        else { throw AgentError("session_locked", "La sesión está bloqueada.") }
        if space.current { return space }
        guard state.busy == false, state.animating == false, NSEvent.pressedMouseButtons == 0 else {
            throw AgentError("busy", "Espera a que termine la navegación actual.")
        }
        let keys = NativeKeys.read()
        guard keys.verified, let key = SpaceTarget(rawValue: space.number + 1),
              let chord = keys.spaces[key], chord.modifiers != 0,
              keys.spaces.values.filter({ $0 == chord }).count == 1,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(chord.code), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(chord.code), keyDown: false) else {
            throw AgentError("shortcut_unavailable", "Activa un atajo único para este escritorio en Mission Control.")
        }
        var flags = CGEventFlags()
        for (mask, flag) in [(cmdKey, CGEventFlags.maskCommand), (controlKey, .maskControl),
                             (optionKey, .maskAlternate), (shiftKey, .maskShift), (kEventKeyModifierFnMask, .maskSecondaryFn)]
            where chord.modifiers & UInt32(mask) != 0 { flags.insert(flag) }
        guard Desktop.currentID() == state.space, SpaceInfo.list().contains(space),
              NativeKeys.read().spaces[key] == chord else { throw AgentError.changed }
        try checkSession(session)
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.04)
            if let current = SpaceInfo.list().first(where: \.current) {
                if current.id == space.id && current.number == space.number {
                    _ = try settled(space: current, minimumQuiet: 0.45)
                    return current
                }
                if current.id != state.space { throw AgentError.changed }
            }
        }
        throw AgentError("unconfirmed", "macOS no confirmó el cambio de escritorio.")
    }

    struct Confirmation: Encodable {
        enum CodingKeys: String, CodingKey { case status, spaceNumber, focused }
        let settledFrame: CGRect?
        let status = "settled"
        let spaceNumber: Int
        let focused: UInt32?
    }

    static func settled(space: SpaceInfo, expected: SavedWindow? = nil, timeout: Int = 4,
                                minimumQuiet: TimeInterval = 0.12) throws -> Confirmation {
        guard AXIsProcessTrusted() else { throw AgentError("accessibility_required", "Falta Accesibilidad.") }
        let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
        var stability = LayoutStability(minimumQuiet: minimumQuiet)
        repeat {
            guard SpaceInfo.list().contains(space), let desktop = Desktop.current(), desktop.id == space.id else {
                throw AgentError.changed
            }
            let live = try LayoutPort.current()
            guard live.space == desktop.id else { throw AgentError.changed }
            guard let busy = live.busy, let animating = live.animating else {
                throw AgentError("upgrade_required", "Abre NativeColumns 0.44 o posterior.")
            }
            let reading = Window.focusReading()
            let id: UInt32? = if case let .window(value) = reading { value } else { nil }
            let inventory = try Window.inventory(desktop).map { $0.1 }
            let frames = Dictionary(uniqueKeysWithValues: inventory.map { ($0.id, $0.frame) })
            let validFocus = expected.map { target in
                id == target.id && inventory.contains(where: target.matches)
                    && (live.strip?.order.contains(target.id) != true || live.strip?.current == target.id)
            } ?? (reading != .unavailable)
            if stability.sample(at: CACurrentMediaTime(), busy: busy || animating, focus: id,
                                validFocus: validFocus, frames: frames, targets: live.frames, area: desktop.area) {
                guard SpaceInfo.list().contains(space) else { throw AgentError.changed }
                return Confirmation(settledFrame: id.flatMap { frames[$0] }, spaceNumber: space.number, focused: id)
            }
            Thread.sleep(forTimeInterval: 0.03)
        } while ContinuousClock.now < deadline
        throw AgentError("settle_timeout", "No se confirmaron foco y posiciones estables dentro del plazo.")
    }
}
