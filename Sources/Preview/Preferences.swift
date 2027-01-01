import AppKit
import SwiftUI
import Columns

enum Accent: String, CaseIterable {
    case blue = "Azul", mint = "Menta", orange = "Naranja", purple = "Violeta", pink = "Rosa"
    var color: NSColor {
        switch self {
        case .blue: .systemBlue
        case .mint: .systemMint
        case .orange: .systemOrange
        case .purple: .systemPurple
        case .pink: .systemPink
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    let keyboard = KeyboardModel()
    @Published var menuTiming = UserDefaults.standard.data(forKey: "menuTiming").flatMap {
        try? JSONDecoder().decode(MenuTiming.self, from: $0)
    } ?? MenuTiming() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(menuTiming), forKey: "menuTiming") }
    }
    @Published var trusted = AXIsProcessTrusted()
    @Published var checkedAt = Date()
    var arrowStatus: String {
        if !trusted { return "Las flechas requieren Accesibilidad" }
        if !available { return "Flechas desactivadas en este escritorio" }
        if !managed { return "Pulsa \(keyboard.label(.tile)) para activar las columnas y las flechas" }
        return arrows ? "Flechas activas" : "Flechas inactivas · Se requieren dos ventanas y foco en una columna"
    }

    func verifyAccess() {
        trusted = AXIsProcessTrusted()
        checkedAt = Date()
        redraw?()
    }

    @Published var ruleBundle = ""
    var saveRules: (([WindowRule], [WindowRule]) -> Bool)?
    @Published var diagnosis = "Sin ventana compatible"
    @Published var name = ""
    @Published var title = ""
    @Published var icon: NSImage?
    @Published var unavailable = 0
    @Published var arrows = false
    @Published var managed = false
    @Published var compactBar = UserDefaults.standard.bool(forKey: "compactBar") {
        didSet { UserDefaults.standard.set(compactBar, forKey: "compactBar"); redraw?() }
    }
    @Published var showSpaceNumber = UserDefaults.standard.object(forKey: "showSpaceNumber") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showSpaceNumber, forKey: "showSpaceNumber"); redraw?() }
    }
    @Published var available = false
    @Published var writeMode = WriteMode(rawValue: UserDefaults.standard.string(forKey: "writeMode") ?? "")
        ?? (UserDefaults.standard.bool(forKey: "parallelMotion") ? .parallel : .serial) {
        didSet { UserDefaults.standard.set(writeMode.rawValue, forKey: "writeMode") }
    }
    @Published var motionStyle = MotionStyle(rawValue: UserDefaults.standard.string(forKey: "motionStyle") ?? "")
        ?? (UserDefaults.standard.object(forKey: "animateScroll") as? Bool == false ? .instant : .native) {
        didSet { UserDefaults.standard.set(motionStyle.rawValue, forKey: "motionStyle"); redraw?() }
    }
    @Published var motionSpeed = min(1.5, max(0.5, UserDefaults.standard.object(forKey: "motionSpeed") as? Double ?? 1)) {
        didSet { UserDefaults.standard.set(motionSpeed, forKey: "motionSpeed") }
    }
    @Published var outline = UserDefaults.standard.object(forKey: "outline") as? Bool ?? true {
        didSet { UserDefaults.standard.set(outline, forKey: "outline"); redraw?() }
    }
    @Published var animateOutline = UserDefaults.standard.object(forKey: "animateOutline") as? Bool ?? true {
        didSet { UserDefaults.standard.set(animateOutline, forKey: "animateOutline"); redraw?() }
    }
    @Published var accent = Accent(rawValue: UserDefaults.standard.string(forKey: "accent") ?? "") ?? .blue {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: "accent"); redraw?() }
    }
    @Published var thickness = min(5, max(1, UserDefaults.standard.object(forKey: "thickness") as? Int ?? 3)) {
        didSet { UserDefaults.standard.set(thickness, forKey: "thickness"); redraw?() }
    }
    @Published var automaticRadius = UserDefaults.standard.object(forKey: "automaticRadius") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automaticRadius, forKey: "automaticRadius"); redraw?() }
    }
    @Published var manualRadius = min(48, max(0, UserDefaults.standard.object(forKey: "manualRadius") as? Int ?? 16)) {
        didSet { UserDefaults.standard.set(manualRadius, forKey: "manualRadius"); redraw?() }
    }
    @Published var continuousCorners = UserDefaults.standard.object(forKey: "continuousCorners") as? Bool ?? true {
        didSet { UserDefaults.standard.set(continuousCorners, forKey: "continuousCorners"); redraw?() }
    }
    @Published var borderGap = min(8, max(0, UserDefaults.standard.integer(forKey: "borderGap"))) {
        didSet { UserDefaults.standard.set(borderGap, forKey: "borderGap"); redraw?() }
    }
    var redraw: (() -> Void)?
    var updateScratchpad: (() -> Void)?
    @Published var scratchpadPinned = UserDefaults.standard.bool(forKey: "scratchpadPinned") {
        didSet {
            UserDefaults.standard.set(scratchpadPinned, forKey: "scratchpadPinned")
            updateScratchpad?()
        }
    }
    @Published var scratchpadAutoHideBar = UserDefaults.standard.object(forKey: "scratchpadAutoHideBar") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(scratchpadAutoHideBar, forKey: "scratchpadAutoHideBar")
            updateScratchpad?()
        }
    }
    @Published var scratchpadDim = UserDefaults.standard.object(forKey: "scratchpadDim") as? Double ?? 0.32 {
        didSet {
            UserDefaults.standard.set(scratchpadDim, forKey: "scratchpadDim")
            updateScratchpad?()
        }
    }
    @Published var scratchpadFavorites = UserDefaults.standard.stringArray(forKey: "scratchpadFavorites") ?? [] {
        didSet { UserDefaults.standard.set(scratchpadFavorites, forKey: "scratchpadFavorites") }
    }
    var quit: (() -> Void)?
    @Published var config = WorkspaceConfig()
    @Published var spaces: [SpaceInfo] = []
    var selectMode: ((SpaceInfo, LayoutMode) -> Void)?
    var updateGaps: ((Gaps) -> Void)?
    var refreshSpaces: (() -> [SpaceInfo])?
    @Published var windowFloating: Bool?
    var toggleWindow: (() -> Void)?
    var toggle: (() -> Void)?

    func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

@MainActor
final class PreferencesPanel: NSPanel {
    init(model: Preferences) {
        let host = NSHostingView(rootView: SettingsView(model: model))
        host.sizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
        super.init(contentRect: NSRect(origin: .zero, size: NSSize(width: 610, height: 480)),
                   styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "NativeColumns"
        contentView = host
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        collectionBehavior = [.moveToActiveSpace, .ignoresCycle]
        if let area = NSScreen.main?.visibleFrame {
            setFrameTopLeftPoint(NSPoint(x: area.maxX - frame.width - 22, y: area.maxY - 22))
        }
        setFrameAutosaveName("NativeColumnsSettings15")
    }
}
