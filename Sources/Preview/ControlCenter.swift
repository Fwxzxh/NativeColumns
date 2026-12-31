import Columns
import SwiftUI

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

    func image(previousWidth: CGFloat? = nil, pose: MenuPose? = nil) -> NSImage? {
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
                if let marker = state.marker {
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
    var id: UInt32 { record.id }
}

enum MenuAction {
    case focus(SavedWindow)
    case command(Command)
    case settings
}

struct ControlView: View {
    @ObservedObject var keyboard: KeyboardModel
    let number: Int?
    let trusted: Bool
    let available: Bool
    let diagram: Diagram?
    let windows: [MenuWindow]
    let focus: UInt32?
    let motionWarnings: [String]
    let accent: Color
    let perform: (MenuAction) -> Void
    @State private var hover: UInt32?
    private var tiled: Bool { diagram != nil }
    private var selected: MenuWindow? { windows.first { $0.id == focus } }
    private var floating: [MenuWindow] { windows.filter { !(diagram?.ids.contains($0.id) ?? false) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(number.map { "Escritorio \($0)" } ?? "NativeColumns").font(.headline)
                Spacer()
                if trusted && available {
                    Button {
                        perform(.command(.toggleLayout))
                    } label: {
                        Label(
                            tiled ? "Tiling" : "Flotante",
                            systemImage: tiled ? "rectangle.split.2x1" : "rectangle.on.rectangle")
                    }.controlSize(.small).help("Alternar modo · \(keyboard.label(.toggleLayout))")
                }
            }
            if !trusted || !available {
                Label(
                    !trusted
                        ? "Activa Accesibilidad en Configuración." : "Selecciona un escritorio normal de macOS.",
                    systemImage: !trusted ? "hand.raised" : "rectangle.dashed"
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                if let diagram, diagram.count > 0 { preview(diagram) }
                if !motionWarnings.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Posible retraso al mover columnas").font(.callout.bold())
                            Text("macOS puede añadir otra animación en \(motionWarnings.formatted(.list(type: .and))).")
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityElement(children: .combine)
                }
                if windows.isEmpty {
                    Text("Sin ventanas compatibles").foregroundStyle(.secondary)
                } else if !floating.isEmpty {
                    if tiled { Text("Flotantes").font(.caption.bold()).foregroundStyle(.secondary) }
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(floating) { item in
                                Button {
                                    perform(.focus(item.record))
                                } label: {
                                    HStack {
                                        if let icon = item.icon {
                                            Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                                        }
                                        Text(item.name).lineLimit(1)
                                        Spacer()
                                        if focus == item.id {
                                            Image(systemName: "checkmark").foregroundStyle(accent)
                                        }
                                    }.padding(.horizontal, 6).frame(height: 30)
                                        .background(
                                            hover == item.id ? Color.primary.opacity(0.09) : .clear,
                                            in: RoundedRectangle(cornerRadius: 6)
                                        )
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).onHover { hover = $0 ? item.id : nil }
                            }
                        }
                    }.frame(height: min(158, CGFloat(floating.count) * 32 - 2))
                }
                if tiled {
                    Divider()
                    VStack(spacing: 3) {
                        let inGrid = focus.map { diagram?.ids.contains($0) == true } ?? false
                        action(
                            inGrid ? "Separar del mosaico" : "Volver al mosaico",
                            "rectangle.on.rectangle", .toggleFloating
                        )
                        .disabled(selected == nil)
                        if let focus, let tabs = diagram?.tabMode(for: focus) {
                            action(tabs ? "Volver a filas" : "Mostrar como pestañas",
                                   tabs ? "rectangle.split.1x2" : "macwindow.on.rectangle", .toggleTabs)
                        }
                        action("Ancho completo", "arrow.left.and.right", .fullWidth)
                            .disabled(!inGrid || (diagram?.count ?? 0) < 2)
                        action("Equilibrar ventanas", "rectangle.split.2x1", .balance)
                            .disabled(!inGrid || (diagram?.ids.count ?? 0) < 2)
                    }
                }
            }
            action("Navegador de ventanas", "rectangle.grid.3x2", .navigator)
            Divider()
            HStack {
                Button {
                    perform(.settings)
                } label: {
                    Label("Configuración…", systemImage: "gearshape")
                }
                .help(keyboard.label(.settings))
                Spacer()
                Button("Salir") { perform(.command(.quit)) }.help(keyboard.label(.quit))
            }.controlSize(.small)
        }.padding(16).frame(width: trusted && available ? (diagram?.previewWidth ?? 300) + 32 : 332)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
            .fixedSize(horizontal: false, vertical: true)
    }

    private let cellInset: CGFloat = 3
    private let tabHeight: CGFloat = 28
    private let tabGap: CGFloat = 8

    private func preview(_ map: Diagram) -> some View {
        let size = map.previewSize
        let cells = map.cells(size: size, compact: false, focus: focus)
        return VStack(spacing: 8) {
            let selected = cells.first { $0.id == focus }?.rect ?? .zero
            let anchor = UnitPoint(
                x: min(1, max(0, (selected.midX - map.previewWidth / 2) / max(1, size.width - map.previewWidth))),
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
                Text(map.ids.count == 1 ? "1 ventana" : "\(map.ids.count) ventanas")
                Text("·")
                Text(map.count == 1 ? "1 columna" : "\(map.count) columnas")
                Spacer(minLength: 4)
                if let id = hover ?? focus, let tab = map.tabPosition(for: id) {
                    Text("Pestaña \(tab.index) de \(tab.count)").monospacedDigit().fixedSize()
                }
                if let label = windows.first(where: { $0.id == (hover ?? focus) })?.name {
                    Text(label).lineLimit(1).foregroundStyle(.primary)
                }
            }.font(.caption).foregroundStyle(.secondary)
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
                            Button { perform(.focus(item.record)) } label: {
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
                            }.buttonStyle(.plain).id(id).help(item.name).accessibilityLabel(item.name)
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
        let active = focus == item.id
        let edge = min(28, size.height - 6, size.width - 6)
        let surface = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let tint = active ? accent : Color.primary
        let hovered = hover == item.id
        return Button {
            perform(.focus(item.record))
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
                                              lineWidth: active ? 1.5 : 1))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 ? item.id : nil }
            .help("Enfocar \(item.name)").accessibilityLabel(item.name)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    @State private var hoveredCommand: Command?

    private func action(_ label: String, _ icon: String, _ command: Command) -> some View {
        Button {
            perform(.command(command))
        } label: {
            HStack {
                Image(systemName: icon).frame(width: 18)
                Text(label)
                Spacer()
                Text(keyboard.label(command)).font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal, 6).frame(height: 27)
                .background(
                    hoveredCommand == command ? Color.primary.opacity(0.08) : .clear,
                    in: RoundedRectangle(cornerRadius: 6)
                ).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hoveredCommand = $0 ? command : nil }
    }
}

// A non-activating panel keeps the external window focused while choosing an action.
final class ControlPanel: NSPanel {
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
        collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
        level = .popUpMenu
        title = "NativeColumns · Centro de control"
    }

    func present(_ view: ControlView, from button: NSStatusBarButton) {
        guard let anchor = button.window, let screen = anchor.screen else { return }
        dismiss()
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let rect = anchor.convertToScreen(button.convert(button.bounds, to: nil))
        let x = min(screen.frame.maxX - size.width - 8, max(screen.frame.minX + 8, rect.midX - size.width / 2))
        setFrame(
            CGRect(x: x.rounded(), y: rect.minY - size.height - 6, width: size.width, height: size.height),
            display: false)
        contentView = host
        orderFrontRegardless()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        outside = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in self?.dismiss() }
        local = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self, weak anchor] event in
            if event.window !== self && event.window !== anchor { self?.dismiss() }
            return event
        }
    }

    func dismiss() {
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
