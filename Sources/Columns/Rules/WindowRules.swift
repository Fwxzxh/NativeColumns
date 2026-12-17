import Foundation

public enum WindowMode: String, Sendable {
    case tiled = "Columnas", floating = "Flotante", ignored = "Ignorada", deferred = "Pendiente"
}

public struct Decision: Equatable, Sendable {
    public let mode: WindowMode
    public let reason: String
    public init(_ mode: WindowMode, _ reason: String) {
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

public enum WindowRules {
    private static let utilities: Set<String> = [
        "com.apple.calculator", "com.apple.systempreferences", "com.apple.iphonesimulator",
        "com.apple.screensharing", "com.apple.photobooth", "com.apple.remotedesktop"
    ]
    private static let system: Set<String> = [
        "com.apple.dock", "com.apple.controlcenter", "com.apple.spotlight",
        "com.apple.notificationcenterui", "com.apple.systemuiserver", "local.nativecolumns.manager"
    ]

    public static let ardia = "com.ardia.browser"

    // Bitwarden 2026.11 opens FIDO2 prompts at height 570 with one of
    // three configured widths. Ardia can publish the frame before the title.
    private static func passkeyPrompt(_ w: WindowFacts) -> Bool {
        guard w.bundle == ardia, let size = w.size,
              size.height == 570, [380, 480, 600].contains(size.width) else { return false }
        let title = (w.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return title.isEmpty || title == "ardia" || title.contains("bitwarden")
    }

    public static func browser(_ bundle: String) -> Bool {
        ["com.apple.safari", "org.mozilla.firefox", "com.google.chrome", "com.brave.browser",
         "com.microsoft.edgemac", "company.thebrowser.dia", "app.zen-browser.zen"].contains(bundle.lowercased())
    }

    public static func classify(_ w: WindowFacts) -> Decision {
        if system.contains(w.bundle) || w.bundle.hasPrefix("com.apple.inputmethod.") {
            return Decision(.ignored, "Interfaz de macOS")
        }
        if w.fullscreen || w.minimized || w.subrole == "AXFullScreenWindow" {
            return Decision(.ignored, "Pantalla completa o minimizada")
        }
        if w.layer != 0 || w.child || w.role == "AXHelpTag" {
            return Decision(.ignored, "Superposición o ventana secundaria")
        }
        if browser(w.bundle), let title = w.title?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
           ["picture in picture", "imagen en imagen", "imagen dentro de imagen"].contains(
            title.replacingOccurrences(of: "-", with: " ")) {
            return Decision(.ignored, "Vídeo flotante")
        }
        if utilities.contains(w.bundle) { return Decision(.floating, "Utilidad de macOS") }
        if w.modal || w.role == "AXSheet" || w.subrole == "AXDialog" || w.subrole == "AXFloatingWindow" {
            return Decision(.floating, "Diálogo o panel")
        }
        guard let role = w.role, let subrole = w.subrole else { return Decision(.deferred, "Faltan datos de la ventana") }
        guard role == "AXWindow", subrole == "AXStandardWindow" else { return Decision(.ignored, "Elemento auxiliar") }
        if passkeyPrompt(w) { return Decision(.floating, "Solicitud de passkey de Bitwarden") }
        guard let move = w.movable, let resize = w.resizable else { return Decision(.deferred, "Comprobando tamaño y posición") }
        guard move && resize else { return Decision(.floating, "Posición o tamaño fijo") }
        return Decision(.tiled, "Ventana estándar")
    }
}
