import Columns
import SwiftUI
import UniformTypeIdentifiers

struct MenuGlyph: Equatable {
    static func itemWidth(compact: Bool, numbered: Bool) -> CGFloat {
        // Reserve two digits so switching Spaces never shifts adjacent items.
        (compact ? 22 : Diagram.maxBarWidth) + (numbered ? 32 : 16)
    }

    static func spaceTitle(_ number: Int) -> String {
        // Add three points to AppKit's native title-to-image gap at 12 pt.
        "\(number) "
    }

    func canAnimate(from previous: MenuGlyph?) -> Bool {
        // WindowServer can report a switch before shortcut prediction runs.
        trusted && available && previous?.trusted == true && previous?.available == true
    }

    let diagram: Diagram?
    let focus: UInt32?
    let trusted: Bool
    let available: Bool
    var compact = false
    var floatingMap: FloatingMap?

    var floating: Bool { trusted && available && diagram == nil }

    func image(previousWidth: CGFloat? = nil, pose: MenuPose? = nil, movingIndicators: Bool = false) -> NSImage? {
        if floating { return FloatingMap.image(floatingMap, compact: compact, previousWidth: previousWidth) }
        let icon: NSImage?
        if !trusted || !available || (diagram?.count ?? 0) == 0 {
            let symbol =
                !trusted
                ? "exclamationmark.triangle"
                : (!available ? "rectangle.dashed" : "rectangle")
            icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        } else {
            let width: CGFloat = compact ? 22 : diagram!.barWidth
            let size = CGSize(width: width, height: compact ? 16 : 18)
            let cells = diagram!.cells(size: CGSize(width: width, height: 16), compact: true, focus: focus)
            let viewport = compact ? nil : diagram!.viewport(in: cells)
            let state = pose ?? MenuPose(cells: cells, focus: focus, compact: compact, viewport: viewport)
            icon = NSImage(size: size, flipped: true) { _ in
                func outline(_ box: CGRect) -> NSBezierPath {
                    let r = min(1.7, box.width / 3, box.height / 3)
                    return NSBezierPath(roundedRect: box, xRadius: r, yRadius: r)
                }
                NSColor.black.set()
                for cell in cells {
                    let box = MenuPose.box(cell, compact: compact, marker: state.marker != nil)
                    if let first = cell.tabs.first, let thumb = state.thumbs[first] {
                        NSColor.black.withAlphaComponent(0.36).setFill()
                        if box.width / CGFloat(cell.tabs.count) >= 2.5 {
                            for i in cell.tabs.indices {
                                let segment = MenuPose.thumb(box, i, cell.tabs.count)
                                if segment != thumb {
                                    NSBezierPath(roundedRect: segment, xRadius: 0.7, yRadius: 0.7).fill()
                                }
                            }
                        } else {
                            let track = CGRect(x: box.minX, y: box.minY, width: box.width, height: 2.5)
                            NSBezierPath(roundedRect: track, xRadius: 1, yRadius: 1).fill()
                        }
                        NSColor.black.setFill()
                        NSBezierPath(roundedRect: thumb, xRadius: 0.7, yRadius: 0.7).fill()
                    }
                    let body = MenuPose.body(cell, box)
                    if body != state.focus {
                        let path = outline(body)
                        path.lineWidth = 1.1
                        path.stroke()
                    }
                }
                if let focus = state.focus { outline(focus).fill() }
                if !movingIndicators, let marker = state.marker {
                    NSBezierPath(roundedRect: marker, xRadius: 0.75, yRadius: 0.75).fill()
                }
                return true
            }
        }
        icon?.isTemplate = true
        return icon
    }
}

struct MenuWindow: Identifiable {
    let record: SavedWindow
    let name: String
    let icon: NSImage?
    var title: String? = nil
    var detached = false
    var id: UInt32 { record.id }
    var caption: String {
        guard let title, !title.isEmpty, title != name else { return name }
        return "\(name) · \(title)"
    }
}

enum MenuAction {
    case scratchpadAdd(SavedWindow)
    case edit(WindowAction.Operation)
    case visit(SpaceInfo)
    case command(Command)
    case settings
}

// Only accept drags originating in the current panel, never arbitrary window IDs.
struct PanelDrag {
    struct Payload: Codable, Transferable {
        let panel: UUID
        let id: UInt32
        static var transferRepresentation: some TransferRepresentation {
            CodableRepresentation(contentType: UTType(exportedAs: "local.nativecolumns.panel-window"))
                .visibility(.ownProcess)
        }
    }

    private let token = UUID()
    func payload(_ id: UInt32) -> Payload { Payload(panel: token, id: id) }

    func source(_ values: [Payload], windows: [MenuWindow]) -> UInt32? {
        guard values.count == 1, let value = values.first, value.panel == token,
              windows.contains(where: { $0.id == value.id }) else { return nil }
        return value.id
    }
}

struct ControlView: View {
    @ObservedObject var keyboard: KeyboardModel
    let spaces: [SpaceInfo]
    let occupied: Set<UInt64>
    let trusted: Bool
    let available: Bool
    let diagram: Diagram?
    let columns: [Strip.ColumnInfo]
    let windows: [MenuWindow]
    let focus: UInt32?
    let motionWarnings: [String]
    let message: String?
    let accent: Color
    var scratchpadApps: [NSRunningApplication] = []
    var scratchpadActive = false
    var scratchpadPinned = false
    let perform: (MenuAction) -> Void
    @State private var hover: UInt32?
    @State private var dropScratchpad = false
    @State private var dropSpace: UInt64?
    @State private var dropWindow: UInt32?
    private let drag = PanelDrag()
    private var tiled: Bool { diagram != nil }
    private var selected: MenuWindow? { windows.first { $0.id == focus } }
    private var floating: [MenuWindow] { windows.filter { !(diagram?.ids.contains($0.id) ?? false) } }
    private var hasQuickActions: Bool {
        guard let diagram else { return false }
        return diagram.ids.count > 1 || selected.map { $0.detached || diagram.ids.contains($0.id) } == true
    }
    private var number: Int? { spaces.first(where: \.current)?.number }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(number.map { "Escritorio \($0)" } ?? "NativeColumns")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                if trusted && available {
                    Menu {
                        Button("Mosaico") { perform(.command(.toggleLayout)) }.disabled(tiled)
                        Button("Flotante") { perform(.command(.toggleLayout)) }.disabled(!tiled)
                    } label: {
                        Label(tiled ? "Mosaico" : "Flotante",
                              systemImage: tiled ? "rectangle.split.2x1" : "rectangle.on.rectangle")
                    }.menuStyle(.borderlessButton).fixedSize()
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 9).frame(height: 28)
                        .background(.primary.opacity(0.08), in: Capsule())
                        .help("Cambiar modo · \(keyboard.label(.toggleLayout))")
                }
            }
            if !trusted || !available {
                Label(!trusted ? "Activa Accesibilidad en Configuración." : "Selecciona un escritorio normal de macOS.",
                      systemImage: !trusted ? "hand.raised" : "rectangle.dashed")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                if !spaces.isEmpty { desktops }
                if let message {
                    Label(message, systemImage: "exclamationmark.triangle").font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let diagram, diagram.count > 0 { preview(diagram) }
                if windows.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "macwindow").font(.title)
                        Text("Sin ventanas compatibles")
                    }.foregroundStyle(.secondary).frame(maxWidth: .infinity).frame(height: 112)
                } else if !floating.isEmpty {
                    if let diagram, diagram.count > 0 { Divider() }
                    floatingList
                }
                if !motionWarnings.isEmpty {
                    Label("macOS puede añadir otra animación en \(motionWarnings.formatted(.list(type: .and))).",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if hasQuickActions { actions }
                Divider()
                scratchpadRow
            }
            Divider()
            HStack {
                Button { perform(.command(.navigator)) } label: {
                    Label("Buscar ventana", systemImage: "magnifyingglass")
                }.help(keyboard.label(.navigator))
                Spacer()
                Button { perform(.settings) } label: {
                    Label("Ajustes", systemImage: "slider.horizontal.3")
                }.foregroundStyle(.secondary).help(keyboard.label(.settings))
                if !hasQuickActions || !trusted || !available { overflow }
            }.buttonStyle(.plain).frame(height: 22)
        }
        .padding(16).frame(width: 402)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(.primary.opacity(0.16)))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var scratchpadRow: some View {
        Button { perform(.command(.scratchpad)) } label: {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up")
                    .foregroundStyle(scratchpadActive || dropScratchpad ? accent : .secondary)
                Text(dropScratchpad ? "Añadir app al scratchpad" : "Scratchpad").fontWeight(.medium)
                if scratchpadPinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary) }
                if !dropScratchpad {
                    HStack(spacing: -3) {
                        ForEach(scratchpadApps.prefix(4), id: \.processIdentifier) { app in
                            if let icon = app.icon { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
                        }
                    }
                    if scratchpadApps.count > 4 { Text("+\(scratchpadApps.count - 4)").font(.caption) }
                }
                Spacer()
                Text(scratchpadActive ? "Ocultar" : "Abrir").foregroundStyle(.secondary)
                Text(keyboard.label(.scratchpad)).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).frame(height: 34)
            .background(accent.opacity(dropScratchpad ? 0.22 : scratchpadActive ? 0.12 : 0.05),
                        in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Arrastra una ventana para compartir toda su aplicación")
            .dropDestination(for: PanelDrag.Payload.self) { values, _ in
                guard let id = drag.source(values, windows: windows),
                      let item = windows.first(where: { $0.id == id }) else { return false }
                perform(.scratchpadAdd(item.record))
                return true
            } isTargeted: { dropScratchpad = $0 }
    }

    private var desktops: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: min(10, spaces.count)),
                  spacing: 3) {
            ForEach(spaces) { space in
                Button { perform(.visit(space)) } label: {
                    VStack(spacing: 2) {
                        Text("\(space.number)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        Circle().frame(width: 3, height: 3).opacity(occupied.contains(space.id) ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity).frame(height: 33)
                    .foregroundStyle(space.current ? Color.white : .primary)
                    .background(space.current ? accent : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                        dropSpace == space.id ? accent : .clear, lineWidth: 2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Escritorio \(space.number)")
                .accessibilityAddTraits(space.current ? .isSelected : [])
                .help(space.current ? "Escritorio actual" : "Ir al escritorio \(space.number) o soltar una ventana aquí")
                .dropDestination(for: PanelDrag.Payload.self) { values, _ in
                    guard !space.current, let id = drag.source(values, windows: windows) else { return false }
                    perform(.edit(.move(id, destination: space.id)))
                    return true
                } isTargeted: { active in dropSpace = active ? space.id : nil }
            }
        }
        .padding(3).background(.black.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.07)))
    }

    private var floatingList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tiled ? "Flotantes" : "Ventanas").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(floating) { item in
                        Button { perform(.edit(.focus(item.id))) } label: {
                            HStack(spacing: 8) {
                                if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: 25, height: 25) }
                                Text(item.name).lineLimit(1).layoutPriority(1)
                                Spacer(minLength: 4)
                                if let title = item.title, title != item.name {
                                    Text(title).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                                if focus == item.id { Image(systemName: "checkmark").foregroundStyle(accent) }
                            }.padding(.horizontal, 6).frame(height: 35)
                                .background(hover == item.id ? Color.primary.opacity(0.08) : .clear,
                                            in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                        }.buttonStyle(.plain).onHover { hover = $0 ? item.id : nil }
                            .help(item.caption).contextMenu { options(item) }
                            .draggable(drag.payload(item.id)) { dragPreview(item) }
                    }
                }
            }.frame(height: min(143, CGFloat(floating.count) * 36 - 1))
        }
    }

    private func dragPreview(_ item: MenuWindow) -> some View {
        HStack {
            if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: 24, height: 24) }
            Text(item.name)
        }.padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private func options(_ item: MenuWindow) -> some View {
        Button("Enfocar \(item.name)") { perform(.edit(.focus(item.id))) }
        if !scratchpadApps.contains(where: { $0.processIdentifier == item.record.pid }) {
            Button("Añadir app al scratchpad") { perform(.scratchpadAdd(item.record)) }
        }
        if let column = columns.first(where: { $0.ids.contains(item.id) }) {
            Button("Separar del mosaico") { perform(.edit(.floating(item.id, true))) }
            if let other = column.ids.first(where: { $0 != item.id }) {
                Button("Crear columna propia") { perform(.edit(.arrange(.split(item.id, left: false)))) }
                Button(column.tabbed ? "Volver a filas" : "Mostrar como pestañas") {
                    perform(.edit(.arrange(.group(item.id, other, tabs: !column.tabbed))))
                }
            }
            if columns.count > 1 {
                Menu("Apilar con") {
                    ForEach(columns.filter { !$0.ids.contains(item.id) }, id: \.selected) { target in
                        if let other = windows.first(where: { $0.id == target.selected }) {
                            Button(other.caption) {
                                perform(.edit(.arrange(.group(item.id, other.id, tabs: target.tabbed))))
                            }
                        }
                    }
                }
            }
        } else if tiled && item.detached {
            Button("Integrar al mosaico") { perform(.edit(.floating(item.id, false))) }
        }
        if spaces.count > 1 {
            Menu("Mover al escritorio") {
                ForEach(spaces.filter { !$0.current }) { target in
                    Button("Escritorio \(target.number)") { perform(.edit(.move(item.id, destination: target.id))) }
                }
            }
        }
    }

    private var overflow: some View {
        Menu {
            if let selected { options(selected); Divider() }
            Button("Salir de NativeColumns") { perform(.command(.quit)) }
        } label: {
            Image(systemName: "ellipsis")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .frame(width: 35, height: hasQuickActions ? 32 : 24)
            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel("Más acciones")
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if let selected, tiled {
                let column = columns.first { $0.ids.contains(selected.id) }
                if column != nil || selected.detached {
                    action(column == nil ? "Integrar" : "Separar", "rectangle.on.rectangle", .toggleFloating)
                }
                if let column, columns.count > 1 {
                    action(column.full ? "Restaurar" : "Ampliar", "arrow.left.and.right", .fullWidth)
                }
            }
            if (diagram?.ids.count ?? 0) > 1 {
                Button { perform(.edit(.arrange(.balance))) } label: {
                    actionLabel("Equilibrar", "rectangle.split.3x1")
                }.help(keyboard.label(.balance))
            }
            overflow
        }.buttonStyle(.plain)
    }

    private func actionLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            Text(title).lineLimit(1)
        }.font(.system(size: 12, weight: .medium))
            .frame(maxWidth: .infinity).frame(height: 32)
            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
    }

    private func action(_ title: String, _ icon: String, _ command: Command) -> some View {
        Button { perform(.command(command)) } label: { actionLabel(title, icon) }
            .help(keyboard.label(command))
    }

    private let cellInset: CGFloat = 3
    private let tabHeight: CGFloat = 28
    private let tabGap: CGFloat = 8

    private func preview(_ map: Diagram) -> some View {
        let size = CGSize(width: max(370, CGFloat(map.count) * 76), height: max(164, map.previewSize.height))
        let cells = map.cells(size: size, compact: false, focus: focus)
        return VStack(spacing: 8) {
            let selected = cells.first { $0.id == focus }?.rect ?? .zero
            let anchor = UnitPoint(
                x: min(1, max(0, (selected.midX - 185) / max(1, size.width - 370))),
                y: min(1, max(0, (selected.midY - 89) / max(1, size.height - 178))))
            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    ForEach(cells) { cell in
                        if let item = windows.first(where: { $0.id == cell.id }) {
                            let content = cell.rect.insetBy(dx: cellInset, dy: cellInset)
                            let reserved = cell.tabs.isEmpty ? 0 : tabHeight + tabGap
                            VStack(spacing: tabGap) {
                                if !cell.tabs.isEmpty { tabStrip(cell, width: content.width) }
                                tile(item, size: CGSize(width: content.width, height: content.height - reserved))
                            }.id(item.id)
                                .position(x: cell.rect.midX, y: cell.rect.midY)
                        }
                    }
                    if let viewport = map.viewport(in: cells) {
                        let length = viewport.upperBound - viewport.lowerBound
                        Capsule().fill(.primary.opacity(0.09))
                            .frame(width: size.width - 2 * cellInset, height: 3)
                            .position(x: size.width / 2, y: size.height + 4)
                            .allowsHitTesting(false)
                        Capsule().fill(accent).frame(width: max(1, length - 2 * cellInset), height: 3)
                            .position(x: (viewport.lowerBound + viewport.upperBound) / 2, y: size.height + 4)
                            .allowsHitTesting(false)
                    }
                }.frame(width: size.width, height: size.height + 6)
            }
            .defaultScrollAnchor(anchor)
            .frame(height: min(size.height, 178) + 6)
            HStack {
                if (hover ?? focus).flatMap({ map.tabPosition(for: $0) }) == nil {
                    Text(map.ids.count == 1 ? "1 ventana" : "\(map.ids.count) ventanas")
                    Text("·")
                    Text(map.count == 1 ? "1 columna" : "\(map.count) columnas")
                }
                Spacer(minLength: 4)
                if let id = hover ?? focus, let tab = map.tabPosition(for: id) {
                    Text("Pestaña \(tab.index) de \(tab.count)").monospacedDigit().fixedSize()
                }
                if let label = windows.first(where: { $0.id == (hover ?? focus) })?.caption {
                    Text(label).lineLimit(1).truncationMode(.middle).foregroundStyle(.primary).layoutPriority(-1)
                }
            }.font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func tabStrip(_ cell: DiagramCell, width: CGFloat) -> some View {
        let inset: CGFloat = 3
        let buttonWidth = max(24, (width - 2 * inset) / CGFloat(cell.tabs.count))
        return ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(cell.tabs, id: \.self) { id in
                        if let item = windows.first(where: { $0.id == id }) {
                            let selected = id == cell.id
                            Button { perform(.edit(.focus(item.id))) } label: {
                                Group {
                                    if let icon = item.icon {
                                        Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                                    } else {
                                        Text(String(item.name.prefix(1)))
                                    }
                                }.frame(width: buttonWidth, height: tabHeight - 2 * inset)
                                    .background {
                                        let pill = RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        if selected {
                                            pill.fill(accent.opacity(0.22))
                                                .overlay(pill.strokeBorder(accent.opacity(0.65)))
                                        } else if hover == id {
                                            pill.fill(.primary.opacity(0.09))
                                        }
                                    }
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(id).help(item.caption)
                                .contextMenu { options(item) }
                                .draggable(drag.payload(id)) { dragPreview(item) }.accessibilityLabel(item.name)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .onHover { hover = $0 ? id : nil }
                        }
                    }
                }
            }.onAppear { reader.scrollTo(cell.id, anchor: .center) }
        }
        .padding(inset).frame(width: width, height: tabHeight)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.primary.opacity(0.10)))
    }

    private func tile(_ item: MenuWindow, size: CGSize) -> some View {
        let active = focus == item.id || dropWindow == item.id
        let edge = min(size.height > 96 ? 42 : 32, size.height - 6, size.width - 6)
        let surface = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let tint = active ? accent : Color.primary
        let hovered = hover == item.id
        return Button {
            perform(.edit(.focus(item.id)))
        } label: {
            VStack(spacing: 4) {
                if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: edge, height: edge) }
                if size.height > 53 && size.width > 50 {
                    Text(item.name).font(.caption.weight(.medium)).lineLimit(1)
                }
            }.padding(.horizontal, 3).frame(width: size.width, height: size.height)
                .background {
                    surface.fill(LinearGradient(
                        colors: [tint.opacity(active ? 0.21 : 0.085), tint.opacity(active ? 0.12 : 0.045)],
                        startPoint: .top, endPoint: .bottom))
                    if hovered { surface.fill(tint.opacity(0.06)) }
                }
                .overlay(surface.strokeBorder(tint.opacity(active ? 0.92 : (hovered ? 0.35 : 0.13)),
                                              lineWidth: active ? 2 : 1))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 ? item.id : nil }
            .help(item.caption).accessibilityLabel(item.caption)
            .contextMenu { options(item) }
            .draggable(drag.payload(item.id)) { dragPreview(item) }
            .dropDestination(for: PanelDrag.Payload.self) { values, _ in
                guard let id = drag.source(values, windows: windows), id != item.id,
                      diagram?.ids.contains(id) == true else { return false }
                perform(.edit(.arrange(.exchangeWindows(id, item.id))))
                return true
            } isTargeted: { active in dropWindow = active ? item.id : nil }
            .accessibilityAddTraits(active ? .isSelected : [])
    }

}

// A non-activating panel keeps the external window focused while choosing an action.
final class ControlPanel: NSPanel {
    private var refreshTask: Task<Void, Never>?
    private var visitTask: Task<Void, Never>?
    private var outside: Any?
    private var local: Any?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.transient, .ignoresCycle, .canJoinAllSpaces]
        level = .popUpMenu
        title = "NativeColumns · Centro de control"
    }

    func present(_ view: ControlView, from button: NSStatusBarButton) {
        guard let anchor = button.window, let screen = anchor.screen else { return }
        let panel = NSHostingView(rootView: view)
        let preferred = panel.fittingSize
        let rect = anchor.convertToScreen(button.convert(button.bounds, to: nil))
        let maxHeight = max(120, rect.minY - screen.visibleFrame.minY - 14)
        let size = CGSize(width: preferred.width, height: min(preferred.height, maxHeight))
        let host: NSView
        if preferred.height > maxHeight {
            host = NSHostingView(rootView: ScrollView { view }.frame(width: size.width, height: size.height))
        } else {
            host = panel
        }
        let x = min(screen.frame.maxX - size.width - 8, max(screen.frame.minX + 8, rect.midX - size.width / 2))
        setFrame(
            CGRect(x: x.rounded(), y: rect.minY - size.height - 6, width: size.width, height: size.height),
            display: false)
        contentView = host
        guard !isVisible else { return }
        orderFrontRegardless()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        outside = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in self?.dismiss() }
        local = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self, weak anchor] event in
            if event.window !== self && event.window !== anchor { self?.dismiss() }
            return event
        }
    }

    func visit(_ target: SpaceInfo, failure: @escaping (String) -> Void) {
        guard isVisible, !target.current, SpaceInfo.list().contains(target) else { return }
        visitTask?.cancel()
        visitTask = Task { [weak self] in
            let reply = try? await Task.detached {
                try LocalCLI.run(["focus", "--space", String(target.number)])
            }.value
            guard !Task.isCancelled, self?.isVisible == true, reply?.ok != true,
                  Desktop.currentID() != target.id else { return }
            failure(reply?.message ?? "No se pudo cambiar de escritorio.")
        }
    }

    // Activation may precede the Space change. Re-read after the manager has
    // settled the layout, without reopening a panel the user has closed.
    func refreshAfterSwitch(_ refresh: @escaping () -> Void) {
        guard isVisible else { return }
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            for delay in [70, 350] {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                guard self?.isVisible == true, !Task.isCancelled else { return }
                refresh()
            }
        }
    }

    func dismiss() {
        refreshTask?.cancel()
        visitTask?.cancel()
        guard isVisible || outside != nil || local != nil else { return }
        if let outside {
            NSEvent.removeMonitor(outside)
            self.outside = nil
        }
        if let local {
            NSEvent.removeMonitor(local)
            self.local = nil
        }
        orderOut(nil)
        contentView = nil
    }
}
