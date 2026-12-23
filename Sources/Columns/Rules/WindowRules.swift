import Foundation

public enum WindowMode: String, Sendable {
    case tiled = "Columnas", floating = "Flotante", ignored = "Ignorada", deferred = "Pendiente"
}

public struct Decision: Equatable, Sendable {
    public let mode: WindowMode
    public let reason: String
    public let initialWidth: Int?
    public let ruleID: UUID?
    public init(_ mode: WindowMode, _ reason: String, initialWidth: Int? = nil, ruleID: UUID? = nil) {
        self.ruleID = ruleID
        self.initialWidth = initialWidth
        self.mode = mode
        self.reason = reason
    }
}

public struct WindowFacts {
    public let bundle: String
    public var layer = 0
    public var role: String?
    public var subrole: String?
    public var title: String?
    public var size: CGSize?
    public var modal = false
    public var fullscreen = false
    public var minimized = false
    public var child = false
    public var movable: Bool?
    public var resizable: Bool?
    public init(_ bundle: String) { self.bundle = bundle.lowercased() }
}

public struct WindowRule: Identifiable, Codable, Equatable, Sendable {
    public enum Scope: String, Codable, Sendable {
        case standard, dialog, passkey, title
    }

    public let id: UUID
    public let bundle: String
    public var scope: Scope
    public var text: String
    public var mode: LayoutMode
    public var width: Int?

    public init(bundle: String, scope: Scope = .standard, text: String = "",
                mode: LayoutMode = .floating, width: Int? = nil) {
        id = UUID()
        self.bundle = bundle.lowercased()
        self.scope = scope
        self.text = text
        self.mode = mode
        self.width = width
    }

    public var label: String {
        switch scope {
        case .standard: "Ventanas normales"
        case .dialog: "Diálogos y paneles"
        case .passkey: "Passkey de Bitwarden"
        case .title: "Título con «\(text)»"
        }
    }

    public var valid: Bool {
        !bundle.isEmpty && (scope != .passkey || bundle == WindowRules.ardia)
            && (scope == .title ? !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : text.isEmpty)
            && (width.map { mode == .tiling && (5...95).contains($0) } ?? true)
    }

    public func sameTarget(as other: Self) -> Bool {
        bundle == other.bundle && scope == other.scope && text.lowercased() == other.text.lowercased()
    }
}

public enum WindowRules {
    private static let utilities: Set<String> = [
        "com.apple.calculator", "com.apple.systempreferences", "com.apple.iphonesimulator",
        "com.apple.screencontinuity", "com.apple.screensharing", "com.apple.photobooth", "com.apple.remotedesktop"
    ]
    private static let system: Set<String> = [
        "com.apple.dock", "com.apple.controlcenter", "com.apple.spotlight",
        "com.apple.notificationcenterui", "com.apple.systemuiserver", "local.nativecolumns.manager"
    ]

    public static let ardia = "com.ardia.browser"

    // Bitwarden 2026.11 opens FIDO2 prompts at height 570 with one of
    // three configured widths. Ardia can publish the frame before the title.
    public static func passkeySize(_ bundle: String, _ size: CGSize) -> Bool {
        bundle == ardia && size.height == 570 && [380, 480, 600].contains(size.width)
    }

    private static func passkeyPrompt(_ w: WindowFacts) -> Bool {
        guard let size = w.size, passkeySize(w.bundle, size) else { return false }
        let title = (w.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return title.isEmpty || title == "ardia" || title.contains("bitwarden")
    }

    public static func browser(_ bundle: String) -> Bool {
        ["com.apple.safari", "org.mozilla.firefox", "com.google.chrome", "com.brave.browser",
         "com.microsoft.edgemac", "company.thebrowser.dia", "app.zen-browser.zen"].contains(bundle.lowercased())
    }

    public static func scope(for w: WindowFacts) -> WindowRule.Scope {
        if passkeyPrompt(w) { return .passkey }
        if w.modal || w.role == "AXSheet" || w.subrole == "AXDialog" || w.subrole == "AXFloatingWindow" {
            return .dialog
        }
        return .standard
    }

    public static func classify(_ w: WindowFacts, rules: [WindowRule] = []) -> Decision {
        if system.contains(w.bundle) || w.bundle.hasPrefix("com.apple.inputmethod.") {
            return Decision(.ignored, "Interfaz de macOS")
        }
        if w.fullscreen || w.minimized || w.subrole == "AXFullScreenWindow" {
            return Decision(.ignored, w.minimized ? "Ventana minimizada" : "Pantalla completa")
        }
        if w.layer != 0 || w.child || w.role == "AXHelpTag" {
            return Decision(.ignored, "Superposición o ventana secundaria")
        }
        if browser(w.bundle), let title = w.title?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
           ["picture in picture", "imagen en imagen", "imagen dentro de imagen"].contains(
            title.replacingOccurrences(of: "-", with: " ")) {
            return Decision(.ignored, "Vídeo flotante")
        }
        let scope = Self.scope(for: w)
        let dialog = scope == .dialog || w.modal || w.role == "AXSheet" || w.subrole == "AXDialog" || w.subrole == "AXFloatingWindow"
        let standard = w.role == "AXWindow" && w.subrole == "AXStandardWindow"
        let passkey = scope == .passkey
        let candidates = rules.filter { $0.bundle == w.bundle && $0.valid }
        let title = w.title?.lowercased() ?? ""
        let match = candidates.filter { $0.scope == .title && title.contains($0.text.lowercased()) }
            .max { $0.text.count < $1.text.count } ?? candidates.first { $0.scope == scope }
        if let match, standard || dialog {
            let reason = "Regla · " + match.label
            if match.mode == .floating { return Decision(.floating, reason, ruleID: match.id) }
            if w.role == "AXWindow", !w.modal, w.movable == true, w.resizable == true {
                return Decision(.tiled, reason, initialWidth: match.width, ruleID: match.id)
            }
            if w.modal || w.role == "AXSheet" || w.movable == false || w.resizable == false {
                return Decision(.floating, "Modal o fija · no admite columnas")
            }
            return Decision(.deferred, "Comprobando compatibilidad")
        }
        if utilities.contains(w.bundle) { return Decision(.floating, "Utilidad de macOS") }
        if dialog { return Decision(.floating, "Diálogo o panel") }
        guard let role = w.role, let subrole = w.subrole else { return Decision(.deferred, "Faltan datos de la ventana") }
        guard role == "AXWindow", subrole == "AXStandardWindow" else { return Decision(.ignored, "Elemento auxiliar") }
        if passkey { return Decision(.floating, "Solicitud de passkey de Bitwarden") }
        guard let move = w.movable, let resize = w.resizable else { return Decision(.deferred, "Comprobando tamaño y posición") }
        guard move && resize else { return Decision(.floating, "Posición o tamaño fijo") }
        return Decision(.tiled, "Ventana estándar")
    }
}
