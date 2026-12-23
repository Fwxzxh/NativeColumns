import Carbon.HIToolbox
import Columns

struct Shortcut {
    var chord: KeyChord { KeyChord(code, modifiers) }
    static var all: [Self] { global + floating + navigation }
    let command: Command
    let code: Int
    let modifiers: UInt32

    init(_ command: Command, _ code: Int, shift: Bool = false, control: Bool = false) {
        self.command = command
        self.code = code
        self.modifiers = UInt32(optionKey | (shift ? shiftKey : 0) | (control ? controlKey : 0))
    }

    static let global = [
        Shortcut(.tile, kVK_ANSI_T),
        Shortcut(.toggleLayout, kVK_ANSI_L, shift: true),
        Shortcut(.restore, kVK_ANSI_T, shift: true),
        Shortcut(.scratchpadAssign, kVK_ANSI_S, shift: true, control: true),
        Shortcut(.scratchpadArrange, kVK_ANSI_R, control: true),
        Shortcut(.scratchpadNext, kVK_ANSI_N, control: true),
        Shortcut(.scratchpad, kVK_ANSI_S, control: true),
        Shortcut(.navigator, kVK_Space, control: true),
        Shortcut(.settings, kVK_ANSI_Comma, control: true),
        Shortcut(.quit, kVK_ANSI_Q, control: true)
    ]
    static let floating = [Shortcut(.toggleFloating, kVK_Space, shift: true)]
    static let navigation = [
        Shortcut(.left, kVK_LeftArrow),
        Shortcut(.right, kVK_RightArrow),
        Shortcut(.toggleTabs, kVK_ANSI_T, control: true),
        Shortcut(.moveLeft, kVK_LeftArrow, shift: true),
        Shortcut(.moveRight, kVK_RightArrow, shift: true),
        Shortcut(.swapLeft, kVK_LeftArrow, shift: true, control: true),
        Shortcut(.swapRight, kVK_RightArrow, shift: true, control: true),
        Shortcut(.up, kVK_UpArrow),
        Shortcut(.down, kVK_DownArrow),
        Shortcut(.swapUp, kVK_UpArrow, shift: true),
        Shortcut(.swapDown, kVK_DownArrow, shift: true),
        Shortcut(.groupLeft, kVK_ANSI_LeftBracket),
        Shortcut(.groupRight, kVK_ANSI_RightBracket),
        Shortcut(.previous, kVK_Tab),
        Shortcut(.firstColumn, kVK_Home),
        Shortcut(.lastColumn, kVK_End),
        Shortcut(.smaller, kVK_ANSI_Comma),
        Shortcut(.larger, kVK_ANSI_Period),
        Shortcut(.shrink, kVK_ANSI_Minus),
        Shortcut(.grow, kVK_ANSI_Equal),
        Shortcut(.balance, kVK_ANSI_B, shift: true),
        Shortcut(.fullWidth, kVK_ANSI_F, shift: true),
        Shortcut(.shorter, kVK_ANSI_Minus, shift: true),
        Shortcut(.taller, kVK_ANSI_Equal, shift: true),
        Shortcut(.resetHeight, kVK_ANSI_R, control: true)
    ]
}

extension Shortcut {
    var title: String {
        switch command {
        case .tile: "Organizar escritorio"
        case .restore: "Restaurar escritorio"
        case .toggleLayout: "Alternar tiling y flotante"
        case .toggleFloating: "Alternar ventana flotante"
        case .quit: "Salir de NativeColumns"
        case .scratchpad: "Mostrar u ocultar scratchpad"
        case .scratchpadAssign: "Añadir o retirar app del scratchpad"
        case .scratchpadArrange: "Ordenar ventanas del scratchpad"
        case .scratchpadNext: "Siguiente app del scratchpad"
        case .navigator: "Navegador de ventanas"
        case .settings: "Mostrar u ocultar ajustes"
        case .left: "Columna izquierda"
        case .right: "Columna derecha"
        case .toggleTabs: "Alternar filas y pestañas"
        case .up: "Fila o pestaña anterior"
        case .down: "Fila o pestaña siguiente"
        case .previous: "Volver al foco anterior"
        case .firstColumn: "Primera columna"
        case .lastColumn: "Última columna"
        case .moveLeft: "Agrupar o separar a la izquierda"
        case .moveRight: "Agrupar o separar a la derecha"
        case .swapLeft: "Mover columna a la izquierda"
        case .swapRight: "Mover columna a la derecha"
        case .swapUp: "Subir fila"
        case .swapDown: "Bajar fila"
        case .groupLeft: "Apilar o separar a la izquierda"
        case .groupRight: "Apilar o separar a la derecha"
        case .smaller: "Ancho anterior · ⅓, ½, ⅔"
        case .larger: "Ancho siguiente · ⅓, ½, ⅔"
        case .shrink: "Reducir ancho un 5 %"
        case .grow: "Aumentar ancho un 5 %"
        case .shorter: "Reducir altura un 5 %"
        case .taller: "Aumentar altura un 5 %"
        case .resetHeight: "Igualar alturas"
        case .balance: "Equilibrar columnas y filas"
        case .fullWidth: "Alternar ancho completo"
        }
    }
}

extension Shortcut {
    var name: String { String(describing: command) }
    static let keyNames: [String:Int] = {
        var keys = ["left":123, "right":124, "down":125, "up":126, "home":115, "end":119,
                    "tab":48, "space":49, "return":36, "escape":53, "delete":51, "`":50]
        for (code, letter) in Array("asdfhgzxcv§bqweryt123465=97-80]ou[ip↩lj'k;\\,/nm.").enumerated()
            where code != 36 { keys[String(letter)] = code }
        return keys
    }()
    static let masks = [("ctrl",controlKey), ("alt",optionKey), ("shift",shiftKey), ("cmd",cmdKey)]

    var binding: String {
        let key = Self.keyNames.first { $0.value == code }!.key
        return (Self.masks.compactMap { (name, mask) in modifiers & UInt32(mask) != 0 ? name : nil } + [key]).joined(separator: "+")
    }

    init(command: Command, binding: String) throws {
        var parts = binding.lowercased().components(separatedBy: "+")
        guard let key = parts.popLast(), let code = Self.keyNames[key], !parts.isEmpty,
              Set(parts).count == parts.count else { throw AgentError.usage }
        var flags: UInt32 = 0
        for part in parts {
            guard let mask = Self.masks.first(where: { $0.0 == part })?.1 else { throw AgentError.usage }
            flags |= UInt32(mask)
        }
        guard flags != UInt32(shiftKey) else { throw AgentError.usage }
        self.command = command
        self.code = code
        modifiers = flags
    }

    func validate(against others: [Shortcut], system: NativeKeys, transfers: Set<SpaceTarget>) throws {
        if let other = others.first(where: { $0.command != command && $0.chord == chord }) {
            throw AgentError("shortcut_conflict", "Ya lo usa \(other.title).")
        }
        if let target = transfers.first(where: { $0.proposed == chord }) {
            throw AgentError("shortcut_conflict", "Ya lo usa Enviar ventana · \(target.name).")
        }
        guard system.verified else { throw AgentError("shortcuts_unavailable", "No se pudieron verificar los atajos de macOS.") }
        guard !system.reserved.contains(chord) else { throw AgentError("shortcut_conflict", "Reservado por macOS.") }
    }
}
