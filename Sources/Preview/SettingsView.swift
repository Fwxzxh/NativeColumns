import Columns
import SwiftUI

enum SectionName: String, CaseIterable {
    case overview = "General"
    case spaces = "Escritorios"
    case gaps = "Márgenes"
    case style = "Apariencia"
    case keys = "Atajos"
    case access = "Permisos"
    var symbol: String {
        switch self {
        case .overview: "house"
        case .spaces: "rectangle.3.group"
        case .gaps: "rectangle.inset.filled"
        case .style: "paintpalette"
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
                        Text("0.15").font(.caption).foregroundStyle(.secondary)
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
                .buttonStyle(.plain).foregroundStyle(.secondary).padding(.leading, 10).help("⌃ ⌥ Q")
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
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch section {
                        case .overview: overview
                        case .spaces: SpaceControls(model: model)
                        case .gaps: GapControls(model: model)
                        case .style: appearance
                        case .keys: shortcuts
                        case .access: permissions
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(1)
                }.id(section)
            }.padding(22).frame(maxWidth: .infinity)
        }.frame(width: 610, height: 480)
            .background(Color(nsColor: .windowBackgroundColor))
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
                            ? "Las ventanas se organizan en columnas. ⌥⇧L activa el modo flotante."
                            : "Mueve las ventanas libremente. ⌥⇧L recupera la distribución."
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                        Text("⌥ ⇧ Espacio").font(.callout).foregroundStyle(.secondary)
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

            Text("Solo se muestra con varias ventanas en tiling.").font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var shortcuts: some View {
        SettingsGroup("Escritorio") {
            key("Alternar modo", "⌥ ⇧ L")
            key("Alternar ventana flotante", "⌥ ⇧ Espacio")
            key("Organizar / restaurar", "⌥ T  /  ⌥ ⇧ T")
            key("Mostrar u ocultar ajustes", "⌃ ⌥ ,")
            key("Salir", "⌃ ⌥ Q")
        }
        SettingsGroup("Columnas y ventanas") {
            key("Foco anterior", "⌥ Tab")
            key("Primera / última columna", "⌥ Inicio / Fin")
            key("Cambiar el foco", "⌥ ← ↑ ↓ →")
            key("Agrupar / separar", "⌥ ⇧ ←  /  →")
            key("Reordenar filas", "⌥ ⇧ ↑  /  ↓")
            key("Mover columna completa", "⌃ ⌥ ⇧ ←  /  →")
            Text(
                "Si está sola, la ventana pasa al pie de la columna vecina. Si ya está apilada, sale hacia el lado elegido. También puedes usar ⌥[ y ⌥]."
            )
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Si no hay altura suficiente, ⌥⇧← y ⌥⇧→ intercambian las columnas.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

        }
        SettingsGroup("Tamaños") {
            key("Ancho · ⅓, ½, ⅔", "⌥ ,  /  .")
            key("Ajustar ancho · 5 %", "⌥ −  /  =")
            key("Ajustar altura · 5 %", "⇧ ⌥ −  /  =")
            key("Igualar alturas", "⌃ ⌥ R")
            key("Ancho completo", "⇧ ⌥ F")
            key("Equilibrar todo", "⇧ ⌥ B")
            if model.unavailable > 0 {
                Text("Atajos ocupados: \(model.unavailable)").foregroundStyle(.orange)
            }

        }
    }

    private func key(_ action: String, _ keys: String) -> some View {
        HStack {
            Text(action).foregroundStyle(.secondary)
            Spacer()
            Text(keys).font(.system(size: 12, weight: .medium, design: .rounded))
        }.font(.callout)
    }
}

private struct SettingsGroup<Content: View>: View {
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

            Text("⌥⇧L cambia el escritorio actual.\n⌥⇧Espacio alterna solo la ventana en foco.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct GapControls: View {
    @ObservedObject var model: Preferences
    private func row(_ name: String, _ key: String, _ value: Int) -> some View {
        Stepper(
            value: Binding(
                get: { value },
                set: { next in
                    var copy = model.config.gaps
                    if copy.set(key, next) { model.updateGaps?(copy) }
                }), in: 0...80
        ) {
            HStack {
                Text(name)
                Spacer()
                Text("\(value) pt").monospacedDigit()
            }
        }
    }
    var body: some View {
        let g = model.config.gaps
        VStack(alignment: .leading, spacing: 10) {
            Text("Márgenes de tiling").font(.headline)
            Text("Para todos los escritorios, desde el área útil de macOS.").font(.caption).foregroundStyle(
                .secondary)
            HStack(spacing: CGFloat(g.inner) * 0.45) {
                ForEach(0..<2, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.accentColor.opacity(index == 0 ? 0.78 : 0.32))
                }
            }
            .padding(
                EdgeInsets(
                    top: CGFloat(g.top) * 0.45, leading: CGFloat(g.left) * 0.45,
                    bottom: CGFloat(g.bottom) * 0.45, trailing: CGFloat(g.right) * 0.45)
            )
            .frame(height: 108).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
            row("Superior", "top", g.top)
            row("Inferior", "bottom", g.bottom)
            row("Izquierdo", "left", g.left)
            row("Derecho", "right", g.right)
            Divider()
            row("Entre ventanas", "inner", g.inner)
            Button("Restablecer a 12 pt") { model.updateGaps?(Gaps()) }
        }
    }
}
