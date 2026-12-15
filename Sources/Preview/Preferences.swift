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
    @Published var trusted = AXIsProcessTrusted()
    @Published var checkedAt = Date()
    var arrowStatus: String {
        if !trusted { return "Las flechas requieren Accesibilidad" }
        if !available { return "Flechas desactivadas en este escritorio" }
        if !managed { return "Pulsa ⌥T para activar las columnas y las flechas" }
        return arrows ? "Flechas activas" : "Flechas inactivas · Se requieren dos ventanas y foco en una columna"
    }

    func verifyAccess() {
        trusted = AXIsProcessTrusted()
        checkedAt = Date()
        redraw?()
    }

    @Published var diagnosis = "Sin ventana compatible"
    @Published var name = ""
    @Published var title = ""
    @Published var icon: NSImage?
    @Published var unavailable = 0
    @Published var arrows = false
    @Published var managed = false
    @Published var available = false
    @Published var motionStyle = MotionStyle(rawValue: UserDefaults.standard.string(forKey: "motionStyle") ?? "")
        ?? (UserDefaults.standard.object(forKey: "animateScroll") as? Bool == false ? .instant : .native) {
        didSet { UserDefaults.standard.set(motionStyle.rawValue, forKey: "motionStyle") }
    }
    @Published var motionSpeed = min(1.5, max(0.5, UserDefaults.standard.object(forKey: "motionSpeed") as? Double ?? 1)) {
        didSet { UserDefaults.standard.set(motionSpeed, forKey: "motionSpeed") }
    }
    @Published var outline = UserDefaults.standard.object(forKey: "outline") as? Bool ?? true {
        didSet { UserDefaults.standard.set(outline, forKey: "outline"); redraw?() }
    }
    @Published var accent = Accent(rawValue: UserDefaults.standard.string(forKey: "accent") ?? "") ?? .blue {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: "accent"); redraw?() }
    }
    @Published var thickness = min(5, max(1, UserDefaults.standard.object(forKey: "thickness") as? Int ?? 3)) {
        didSet { UserDefaults.standard.set(thickness, forKey: "thickness"); redraw?() }
    }
    var redraw: (() -> Void)?
    var quit: (() -> Void)?
    @Published var config = WorkspaceConfig()
    @Published var spaces: [SpaceInfo] = []
    var selectMode: ((SpaceInfo, LayoutMode) -> Void)?
    var updateGaps: ((Gaps) -> Void)?
    var refreshSpaces: (() -> [SpaceInfo])?
    var toggle: (() -> Void)?

    func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct SettingsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSpaces = false
    @State private var showGaps = false
    @State private var showKeys = false
    @ObservedObject var model: Preferences
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Group {
                    if let icon = model.icon {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: "rectangle.split.2x1").font(.system(size: 26)).foregroundStyle(.secondary)
                    }
                }.frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text("VENTANA EN FOCO").font(.caption2.weight(.semibold)).tracking(1).foregroundStyle(.secondary)
                    Text(model.name.isEmpty ? "Sin ventana activa" : model.name).font(.headline).lineLimit(1)
                    if !model.title.isEmpty {
                        Text(model.title).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 54)
            Label(model.diagnosis, systemImage: "rectangle.on.rectangle")
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            HStack {
                Button("Escritorios…") {
                    if let live = model.refreshSpaces?() { model.spaces = live }
                    showSpaces = true
                }.popover(isPresented: $showSpaces) { SpaceControls(model: model) }
                Button("Márgenes…") { showGaps = true }
                    .popover(isPresented: $showGaps) { GapControls(model: model) }
                Spacer()
                Button(model.managed ? "Pasar a flotante" : "Activar tiling") { model.toggle?() }
                    .disabled(!model.trusted || !model.available)
            }
            Divider()
            HStack {
                Label("Accesibilidad", systemImage: "accessibility")
                Spacer()
                Label(model.trusted ? "Autorizada" : "Pendiente",
                      systemImage: model.trusted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(model.trusted ? Color.green : Color.orange).font(.callout)
                Button("Ajustes…") { model.openPrivacy() }
            }
            HStack {
                Text("Verificado a las \(model.checkedAt.formatted(date: .omitted, time: .standard))")
                    .monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button { model.verifyAccess() } label: {
                    Label("Verificar de nuevo", systemImage: "arrow.clockwise")
                }.controlSize(.small)
            }.font(.caption)
            HStack(spacing: 10) {
                AppDragIcon { model.verifyAccess() }.frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("NativeColumns").font(.callout.weight(.semibold))
                    Text("Arrastra este icono a la lista de Accesibilidad en Ajustes y activa el permiso.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            Divider()
            VStack(spacing: 9) {
                HStack {
                    Label("Desplazamiento", systemImage: "arrow.left.and.right")
                    Spacer()
                    Picker("Estilo", selection: $model.motionStyle) {
                        ForEach(MotionStyle.allCases, id: \.self) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }.labelsHidden().frame(width: 148)
                }
                HStack {
                    Text("Velocidad").foregroundStyle(.secondary)
                    Slider(value: $model.motionSpeed, in: 0.5...1.5, step: 0.1)
                        .accessibilityLabel("Velocidad").controlSize(.small)
                    Text(String(format: "%.1f×", model.motionSpeed)).monospacedDigit().frame(width: 42)
                }.font(.callout).disabled(model.motionStyle == .instant || reduceMotion)
                if reduceMotion {
                    Text("macOS tiene activado Reducir movimiento").font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $model.outline) {
                Label("Borde al tener varias ventanas en mosaico", systemImage: "rectangle.inset.filled")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.toggleStyle(.switch).controlSize(.small)
            HStack(spacing: 9) {
                ForEach(Accent.allCases, id: \.self) { accent in
                    Button { model.accent = accent } label: {
                        Circle().fill(Color(nsColor: accent.color)).frame(width: 20, height: 20)
                            .overlay { if model.accent == accent {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            } }
                    }.buttonStyle(.plain).help(accent.rawValue).accessibilityLabel(accent.rawValue)
                }
                Spacer()
                Stepper("Grosor  \(model.thickness) pt", value: $model.thickness, in: 1...5).fixedSize()
            }.disabled(!model.outline).opacity(model.outline ? 1 : 0.45)
            Divider()
            VStack(spacing: 7) {
                Label(model.arrowStatus, systemImage: model.arrows ? "keyboard.fill" : "keyboard")
                    .font(.caption).foregroundStyle(model.arrows ? Color.green : Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                key("Organizar / restaurar", "⌥ T  /  ⇧ ⌥ T")
                key("Cambiar el foco", "⌥ ← ↑ ↓ →")
                key("Agrupar / separar", "⌥ ⇧ ←  /  →")
                key("Mostrar u ocultar ajustes", "⌃ ⌥ ,")
            }
            HStack {
                Text("NativeColumns 0.14").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Ver atajos") { showKeys.toggle() }
                    .controlSize(.small)
                    .popover(isPresented: $showKeys) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Columnas y ventanas").font(.headline)
                            key("Foco anterior", "⌥ Tab")
                            key("Primera / última columna", "⌥ Inicio / Fin")
                            key("Cambiar el foco", "⌥ ← ↑ ↓ →")
                            key("Agrupar / separar", "⌥ ⇧ ←  /  →")
                            key("Reordenar filas", "⌥ ⇧ ↑  /  ↓")
                            key("Mover columna completa", "⌃ ⌥ ⇧ ←  /  →")
                            Text("Si está sola, la ventana pasa al pie de la columna vecina. Si ya está apilada, sale hacia el lado elegido. También puedes usar ⌥[ y ⌥].")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Text("Si no hay altura suficiente, ⌥⇧← y ⌥⇧→ intercambian las columnas.")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Divider()
                            key("Ancho · ⅓, ½, ⅔", "⌥ ,  /  .")
                            key("Ajustar ancho · 5 %", "⌥ −  /  =")
                            key("Ajustar altura · 5 %", "⇧ ⌥ −  /  =")
                            key("Igualar alturas", "⌃ ⌥ R")
                            key("Ancho completo", "⇧ ⌥ F")
                            key("Equilibrar todo", "⇧ ⌥ B")
                            if model.unavailable > 0 {
                                Text("Atajos ocupados: \(model.unavailable)").foregroundStyle(.orange)
                            }
                        }.padding(18).frame(width: 355)
                    }
                Button("Salir") { model.quit?() }.controlSize(.small).help("⌃ ⌥ Q")
            }
        }
        .padding(20).frame(width: 382).fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func key(_ action: String, _ keys: String) -> some View {
        HStack {
            Text(action).foregroundStyle(.secondary)
            Spacer()
            Text(keys).font(.system(size: 12, weight: .medium, design: .rounded))
        }.font(.callout)
    }
}

@MainActor
final class PreferencesPanel: NSPanel {
    init(model: Preferences) {
        let host = NSHostingView(rootView: SettingsView(model: model))
        host.sizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
        super.init(contentRect: NSRect(origin: .zero, size: NSSize(width: 382, height: 470)),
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
        setFrameAutosaveName("NativeColumnsPreferences")
    }
}

struct SpaceControls: View {
    @ObservedObject var model: Preferences
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Escritorios de macOS").font(.headline)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.spaces) { space in
                        HStack {
                            Text("Escritorio \(space.number)")
                            if space.current { Text("Actual").font(.caption).foregroundStyle(Color.accentColor) }
                            Spacer()
                            Picker("Modo", selection: Binding(
                                get: { model.config.modes[space.key] ?? .floating },
                                set: { model.selectMode?(space, $0) }
                            )) {
                                Text("Flotante").tag(LayoutMode.floating)
                                Text("Tiling").tag(LayoutMode.tiling)
                            }.labelsHidden().pickerStyle(.segmented).frame(width: 154)
                        }
                    }
                }
            }.frame(height: min(310, CGFloat(model.spaces.count) * 32))
            Text("⌥⇧L cambia el escritorio actual.\n⌥⇧Espacio alterna solo la ventana en foco.")
                .font(.caption).foregroundStyle(.secondary)
        }.frame(width: 330).padding()
    }
}

struct GapControls: View {
    @ObservedObject var model: Preferences
    private func row(_ name: String, _ key: String, _ value: Int) -> some View {
        Stepper(value: Binding(get: { value }, set: { next in
            var copy = model.config.gaps
            if copy.set(key, next) { model.updateGaps?(copy) }
        }), in: 0...80) {
            HStack { Text(name); Spacer(); Text("\(value) pt").monospacedDigit() }
        }
    }
    var body: some View {
        let g = model.config.gaps
        VStack(alignment: .leading, spacing: 10) {
            Text("Márgenes de tiling").font(.headline)
            Text("Para todos los escritorios, desde el área útil de macOS.").font(.caption).foregroundStyle(.secondary)
            row("Superior", "top", g.top)
            row("Inferior", "bottom", g.bottom)
            row("Izquierdo", "left", g.left)
            row("Derecho", "right", g.right)
            Divider()
            row("Entre ventanas", "inner", g.inner)
            Button("Restablecer a 12 pt") { model.updateGaps?(Gaps()) }
        }.frame(width: 252).padding()
    }
}
