import Columns
import SwiftUI
import UniformTypeIdentifiers

enum SectionName: String, CaseIterable {
    case overview = "General"
    case spaces = "Escritorios"
    case rules = "Reglas"
    case gaps = "Márgenes"
    case style = "Apariencia"
    case scratchpad = "Scratchpad"
    case keys = "Atajos"
    case access = "Permisos"
    var symbol: String {
        switch self {
        case .overview: "house"
        case .spaces: "rectangle.3.group"
        case .rules: "list.bullet.rectangle"
        case .gaps: "rectangle.inset.filled"
        case .style: "paintpalette"
        case .scratchpad: "square.stack.3d.up"
        case .keys: "keyboard"
        case .access: "hand.raised"
        }
    }
}

struct SettingsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var section: SectionName = .overview
    @ObservedObject var model: Preferences

    private var current: SpaceInfo? { model.spaces.first(where: { $0.current }) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    AppDragIcon { model.verifyAccess() }.frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NativeColumns").font(.headline)
                        Text("0.64").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.bottom, 18)
                ForEach(SectionName.allCases, id: \.self) { page in
                    Button {
                        section = page
                        if page == .spaces, let live = model.refreshSpaces?() { model.spaces = live }
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: page.symbol).frame(width: 18)
                            Text(page.rawValue)
                            Spacer()
                            if page == .access && !model.trusted {
                                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                            }
                        }.padding(.horizontal, 9).frame(height: 32)
                            .background(
                                section == page ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7)
                            )
                            .foregroundStyle(section == page ? Color.white : .primary)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(section == page ? .isSelected : [])
                }
                Spacer()
                Divider().padding(.bottom, 7)
                Button {
                    model.quit?()
                } label: {
                    Label("Salir", systemImage: "power")
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).padding(.leading, 10).help(model.keyboard.label(.quit))
            }.padding(.horizontal, 12).padding(.vertical, 20).frame(width: 174)
                .background(.regularMaterial)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(section.rawValue).font(.title2.bold())
                    Spacer()
                    if let current {
                        Label(
                            "Escritorio \(current.number)",
                            systemImage: model.managed ? "rectangle.split.3x1" : "rectangle.on.rectangle"
                        )
                        .font(.callout).foregroundStyle(.secondary)
                    }
                }
                if section == .keys {
                    ShortcutView(model: model, keyboard: model.keyboard)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            switch section {
                            case .overview: overview
                            case .spaces: SpaceControls(model: model)
                            case .rules: RuleControls(model: model)
                            case .gaps: GapControls(model: model)
                            case .style: appearance
                            case .scratchpad: scratchpad
                            case .keys: EmptyView()
                            case .access: permissions
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(1)
                    }.id(section)
                }
            }.padding(22).frame(maxWidth: .infinity)
        }.frame(width: 610, height: 480)
            .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private var scratchpad: some View {
        SettingsGroup("Escritorio flotante") {
            Text("Abre y oculta el scratchpad con \(model.keyboard.label(.scratchpad)). Si está vacío, elige una app con +.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Mantener abierto al cambiar de app", isOn: $model.scratchpadPinned)
            Toggle("Ocultar la barra tras 3 segundos", isOn: $model.scratchpadAutoHideBar)
            HStack {
                Text("Oscurecer fondo")
                Slider(value: $model.scratchpadDim, in: 0.1...0.7, step: 0.01)
                    .accessibilityLabel("Oscurecer fondo")
                Text(model.scratchpadDim, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().frame(width: 43)
            }
        }.toggleStyle(.switch).controlSize(.small)
        SettingsGroup("Apps favoritas") {
            Text("Aparecen en el menú +. Solo se abren cuando las eliges. Al añadir una app se comparten todas las ventanas de su proceso.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(model.scratchpadFavorites, id: \.self) { bundle in
                HStack {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24)
                        Text(url.deletingPathExtension().lastPathComponent)
                    } else { Text(bundle) }
                    Spacer()
                    Button { model.scratchpadFavorites.removeAll { $0 == bundle } } label: {
                        Image(systemName: "minus.circle")
                    }.buttonStyle(.plain).help("Quitar de favoritas")
                }
            }
            Button("Añadir favorita…") {
                let picker = NSOpenPanel()
                picker.allowedContentTypes = [.application]
                picker.directoryURL = URL(fileURLWithPath: "/Applications")
                picker.begin { response in
                    guard response == .OK, let url = picker.url, let id = Bundle(url: url)?.bundleIdentifier,
                          id != Bundle.main.bundleIdentifier, !model.scratchpadFavorites.contains(id) else { return }
                    model.scratchpadFavorites.append(id)
                }
            }
        }
    }

    @ViewBuilder private var overview: some View {
        if !model.trusted {
            permissions
        } else {
            SettingsGroup("Modo del escritorio") {
                Picker(
                    "Modo",
                    selection: Binding(
                        get: { model.managed },
                        set: { next in
                            if next != model.managed { model.toggle?() }
                        })
                ) {
                    Text("Flotante").tag(false)
                    Text("Tiling").tag(true)
                }.labelsHidden().pickerStyle(.segmented).disabled(!model.available)
                Text(
                    !model.available
                        ? "Selecciona un escritorio normal de macOS."
                        : model.managed
                            ? "Las ventanas se organizan en columnas. \(model.keyboard.label(.toggleLayout)) activa el modo flotante."
                            : "Mueve las ventanas libremente. \(model.keyboard.label(.toggleLayout)) recupera la distribución."
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            SettingsGroup("Barra de menús") {
                HStack {
                    Text("Distribución")
                    Spacer()
                    Picker("Ancho del indicador", selection: $model.compactBar) {
                        Text("Adaptable").tag(false)
                        Text("Compacta").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 192)
                }
                Toggle("Mostrar número de escritorio", isOn: $model.showSpaceNumber)
                    .toggleStyle(.switch).controlSize(.small)
                Button("Laboratorio de movimiento…") { MenuLab.open() }
            }
            SettingsGroup("Ventana en foco") {
                HStack(spacing: 12) {
                    Group {
                        if let icon = model.icon {
                            Image(nsImage: icon).resizable()
                        } else {
                            Image(systemName: "rectangle.split.2x1").font(.system(size: 26)).foregroundStyle(
                                .secondary)
                        }
                    }.frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 3) {

                        Text(model.name.isEmpty ? "Sin ventana activa" : model.name).font(.headline).lineLimit(1)
                        if !model.title.isEmpty {
                            Text(model.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 54)
                Label(model.diagnosis, systemImage: "rectangle.on.rectangle")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)

                if let floating = model.windowFloating, model.managed {
                    Divider()
                    HStack {
                        Button(floating ? "Volver a su lugar" : "Separar del mosaico") { model.toggleWindow?() }
                        Spacer()
                        Text(model.keyboard.label(.toggleFloating)).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            Label(model.arrowStatus, systemImage: "keyboard").font(.callout).foregroundStyle(.secondary)
        }
    }

    private var permissions: some View {
        SettingsGroup("Accesibilidad") {
            Text("NativeColumns necesita este permiso para mover las ventanas y cambiar el foco.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Label("Accesibilidad", systemImage: "accessibility")
                Spacer()
                Label(
                    model.trusted ? "Autorizada" : "Pendiente",
                    systemImage: model.trusted ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
                )
                .foregroundStyle(model.trusted ? Color.green : Color.orange).font(.callout)
                Button("Abrir Ajustes…") { model.openPrivacy() }
            }
            HStack {
                Text("Verificado a las \(model.checkedAt.formatted(date: .omitted, time: .standard))")
                    .monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.verifyAccess()
                } label: {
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

        }
    }

    @ViewBuilder private var appearance: some View {
        SettingsGroup("Movimiento") {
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
                Picker("Escrituras", selection: $model.writeMode) {
                    Text("En serie").tag(WriteMode.serial)
                    Text("Paralelas").tag(WriteMode.parallel)
                    Text("Adaptativas (experimental)").tag(WriteMode.adaptive)
                    Text("Asíncronas (experimental)").tag(WriteMode.async)
                }.disabled(model.motionStyle == .instant || reduceMotion)
                if reduceMotion {
                    Text("macOS tiene activado Reducir movimiento").font(.caption).foregroundStyle(.secondary)
                }
            }

        }
        SettingsGroup("Ventana en foco") {
            Toggle(isOn: $model.outline) {
                Label("Mostrar borde de foco", systemImage: "rectangle.inset.filled")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.toggleStyle(.switch).controlSize(.small)
            HStack(spacing: 9) {
                ForEach(Accent.allCases, id: \.self) { accent in
                    Button {
                        model.accent = accent
                    } label: {
                        Circle().fill(Color(nsColor: accent.color)).frame(width: 20, height: 20)
                            .overlay {
                                if model.accent == accent {
                                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                    }.buttonStyle(.plain).help(accent.rawValue).accessibilityLabel(accent.rawValue)
                }
                Spacer()
                Stepper("Grosor  \(model.thickness) pt", value: $model.thickness, in: 1...5).fixedSize()
            }.disabled(!model.outline).opacity(model.outline ? 1 : 0.45)

            if model.outline {
                Divider()
                HStack {
                    Text("Radio de esquina")
                    Spacer()
                    Picker("Radio de esquina", selection: $model.automaticRadius) {
                        Text("Automático").tag(true)
                        Text("Manual").tag(false)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 195)
                }
                if !model.automaticRadius {
                    HStack {
                        Slider(value: Binding(get: { Double(model.manualRadius) },
                                              set: { model.manualRadius = Int($0) }), in: 0...48, step: 1)
                            .accessibilityLabel("Radio en puntos")
                        Text("\(model.manualRadius) pt").monospacedDigit().frame(width: 45)
                    }
                }
                HStack {
                    Text("Curvatura")
                    Spacer()
                    Picker("Curvatura", selection: $model.continuousCorners) {
                        Text("Continua").tag(true)
                        Text("Circular").tag(false)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 195)
                }
                Toggle("Animar al cambiar el foco", isOn: $model.animateOutline)
                    .toggleStyle(.switch).controlSize(.small)
                    .disabled(reduceMotion || model.motionStyle == .instant)
                Stepper(value: $model.borderGap, in: 0...8) {
                    HStack {
                        Text("Separación del borde")
                        Spacer()
                        Text("\(model.borderGap) pt").monospacedDigit()
                    }
                }
            }
            Text("Solo se muestra con varias ventanas en tiling.").font(.callout).foregroundStyle(.secondary)
        }
    }

}

struct SettingsGroup<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
    }
}

struct SpaceControls: View {
    @ObservedObject var model: Preferences
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Escritorios de macOS").font(.headline)

            VStack(spacing: 8) {
                ForEach(model.spaces) { space in
                    HStack {
                        Text("Escritorio \(space.number)")
                        if space.current { Text("Actual").font(.caption).foregroundStyle(Color.accentColor) }
                        Spacer()
                        Picker(
                            "Modo",
                            selection: Binding(
                                get: { model.config.modes[space.key] ?? .floating },
                                set: { model.selectMode?(space, $0) }
                            )
                        ) {
                            Text("Flotante").tag(LayoutMode.floating)
                            Text("Tiling").tag(LayoutMode.tiling)
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 154)
                    }
                }
            }

            Text("\(model.keyboard.label(.toggleLayout)) cambia el escritorio actual.\n\(model.keyboard.label(.toggleFloating)) alterna solo la ventana en foco.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct KeyCaps: View {
    let chord: KeyChord
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(chord.labels.enumerated()), id: \.offset) { _, label in
                Text(label).font(.system(size: label.count == 1 ? 13 : 11, weight: .medium, design: .rounded))
                    .padding(.horizontal, 4).frame(minWidth: 23, minHeight: 22)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.secondary.opacity(0.3)))
                    .shadow(color: .black.opacity(0.09), radius: 0, y: 1)
            }
        }.fixedSize().accessibilityElement(children: .ignore)
            .accessibilityLabel(chord.labels.joined(separator: " + "))
    }
}

private struct ShortcutEditor: View {
    @ObservedObject var keyboard: KeyboardModel
    let item: Shortcut
    @State private var open = false
    @State private var value = ""
    @State private var error = ""

    private func save(_ binding: String?) {
        do {
            try keyboard.change(item.name, binding)
            open = false
        } catch { self.error = (error as? AgentError)?.message ?? "Combinación no válida." }
    }

    var body: some View {
        Button {
            value = keyboard.resolved(item).binding
            error = ""
            open = true
        } label: { Image(systemName: "pencil") }
        .buttonStyle(.borderless).help("Editar atajo")
        .popover(isPresented: $open) {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.title).font(.headline)
                TextField("ctrl+alt+k", text: $value).onSubmit { save(value) }
                Text("Usa ctrl, alt, shift o cmd y una tecla física ANSI. Ejemplo: alt+left").font(.caption)
                if !error.isEmpty { Text(error).foregroundStyle(.red).font(.caption) }
                HStack {
                    Button("Restablecer") { save(nil) }
                    Spacer()
                    Button("Guardar") { save(value) }
                }
            }.padding().frame(width: 300)
        }
    }
}

private struct ShortcutView: View {
    @ObservedObject var model: Preferences
    @ObservedObject var keyboard: KeyboardModel
    enum Page: String, CaseIterable {
        case app = "NativeColumns"
        case send = "Enviar ventana"
        case system = "macOS"
    }
    @State private var page = Page.app
    @State private var category = 0
    private let groups = ["General", "Foco", "Organizar", "Tamaños"]
    private var shortcuts: [Shortcut] {
        switch category {
        case 0: Shortcut.global + Shortcut.floating
        case 1:
            Shortcut.navigation.filter {
                [.left, .right, .up, .down, .previous, .firstColumn, .lastColumn].contains($0.command)
            }
        case 2:
            Shortcut.navigation.filter {
                [.toggleTabs, .moveLeft, .moveRight, .swapLeft, .swapRight, .swapUp, .swapDown, .groupLeft, .groupRight]
                    .contains($0.command)
            }
        default:
            Shortcut.navigation.filter {
                [.smaller, .larger, .shrink, .grow, .balance, .fullWidth, .shorter, .taller, .resetHeight]
                    .contains($0.command)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Origen", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
                Spacer()
                Button {
                    keyboard.refresh?()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Volver a verificar los atajos").accessibilityLabel("Verificar atajos")
            }
            if page == .app {
                HStack(spacing: 12) {
                    ForEach(groups.indices, id: \.self) { i in
                        Button(groups[i]) { category = i }
                            .buttonStyle(.plain).font(.callout.weight(.medium))
                            .foregroundStyle(category == i ? Color.accentColor : Color.secondary)
                            .accessibilityAddTraits(category == i ? .isSelected : [])
                    }
                }
                if !keyboard.conflicts.isEmpty {
                    Label("Atajos ocupados · \(keyboard.conflicts.count)", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            } else if page == .system {
                Label("Mission Control · Solo lectura", systemImage: "lock")
                    .font(.headline)
                Text(
                    "macOS controla la navegación. Aquí aparecen las combinaciones detectadas en Ajustes del Sistema."
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Envía la ventana en foco sin cambiar de escritorio. Activa los atajos que quieras usar.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !model.trusted || !keyboard.supported || !keyboard.system.verified {
                    Text(
                        !model.trusted
                            ? "Activa Accesibilidad en Permisos."
                            : !keyboard.supported
                                ? "Traslado no disponible en este macOS."
                                : "No se pudieron verificar los atajos del sistema."
                    )
                    .foregroundStyle(.orange).font(.caption)
                } else if !keyboard.message.isEmpty {
                    Text(keyboard.message).font(.caption).foregroundStyle(.secondary)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if page == .app {
                        ForEach(shortcuts, id: \.command) { item in
                            HStack {
                                Text(item.title)
                                Spacer()
                                if keyboard.conflicts.contains(item.command) {
                                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).help(
                                        "Combinación ocupada")
                                }
                                KeyCaps(chord: keyboard.resolved(item).chord)
                                ShortcutEditor(keyboard: keyboard, item: item)
                            }.frame(minHeight: 38)
                            Divider()
                        }
                        Text(
                            category == 0
                                ? "La ventana solo se puede separar en un escritorio con tiling."
                                : model.arrowStatus
                        )
                        .font(.caption).foregroundStyle(.secondary).padding(.top, 10)
                    } else {
                        ForEach(SpaceTarget.allCases, id: \.self) { target in
                            HStack(spacing: 6) {
                                if page == .system {
                                    Text(target.name)
                                    Spacer()
                                    if let chord = keyboard.system.spaces[target] {
                                        KeyCaps(chord: chord)
                                    } else {
                                        Text("Sin detectar").foregroundStyle(.secondary).font(.caption)
                                    }
                                } else {
                                    Button(target.name) { keyboard.send?(target) }
                                        .buttonStyle(.link).help("Enviar la ventana en foco")
                                        .disabled(
                                            !model.trusted || !keyboard.supported
                                                || target.destination(
                                                    in: model.spaces.map(\.id),
                                                    current: model.spaces.first(where: { $0.current })?.id ?? 0)
                                                    == nil
                                        )
                                    Spacer()
                                    if keyboard.busy.contains(target) {
                                        Text("Ocupado").foregroundStyle(.orange).font(.caption)
                                    }
                                    KeyCaps(chord: target.proposed)
                                    Toggle(
                                        target.name,
                                        isOn: Binding(
                                            get: { keyboard.enabled.contains(target) },
                                            set: { keyboard.toggle(target, $0) }
                                        )
                                    ).labelsHidden().toggleStyle(.switch).controlSize(.small)
                                        .disabled(
                                            !keyboard.enabled.contains(target)
                                                && (keyboard.busy.contains(target) || !keyboard.system.verified
                                                    || !keyboard.supported)
                                        )
                                }
                            }.frame(minHeight: 37)
                            Divider()
                        }
                    }
                }.padding(.horizontal, 12).padding(.vertical, 5)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
            }.id("\(page.rawValue)-\(category)")
        }.onAppear { keyboard.refresh?() }
    }
}
