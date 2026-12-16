import Columns
import SwiftUI

struct MenuGlyph: Equatable {
    let diagram: Diagram?
    let focus: UInt32?
    let trusted: Bool
    let available: Bool
    var compact = false

    func image() -> NSImage? {
        let icon: NSImage?
        if !trusted || !available || (diagram?.count ?? 0) == 0 {
            let symbol =
                !trusted
                ? "exclamationmark.triangle"
                : (!available ? "rectangle.dashed" : (diagram == nil ? "rectangle.on.rectangle" : "rectangle"))
            icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        } else {
            let width: CGFloat = compact ? 22 : diagram!.barWidth
            let size = CGSize(width: width, height: compact ? 16 : 18)
            let cells = diagram!.cells(size: CGSize(width: width, height: 16), compact: true, focus: focus)
            let viewport = compact ? nil : diagram!.viewport(in: cells)
            icon = NSImage(size: size, flipped: true) { _ in
                NSColor.black.set()
                for cell in cells {
                    let box = cell.rect.insetBy(dx: compact ? 0.85 : 1.1, dy: 0.85)
                        .offsetBy(dx: 0, dy: !compact && viewport == nil ? 1 : 0)
                    let r = min(1.7, box.width / 3, box.height / 3)
                    let path = NSBezierPath(roundedRect: box, xRadius: r, yRadius: r)
                    if cell.id == focus {
                        path.fill()
                    } else {
                        path.lineWidth = 1.1
                        path.stroke()
                    }
                }
                if let viewport {
                    let marker = CGRect(
                        x: viewport.lowerBound, y: 16.5, width: viewport.upperBound - viewport.lowerBound,
                        height: 1.5)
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
    let number: Int?
    let trusted: Bool
    let available: Bool
    let diagram: Diagram?
    let windows: [MenuWindow]
    let focus: UInt32?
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
                    }.controlSize(.small).help("Alternar modo · ⌥⇧L")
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
                            "rectangle.on.rectangle", "⌥ ⇧ Espacio", .toggleFloating
                        )
                        .disabled(selected == nil)
                        if let focus, let tabs = diagram?.tabMode(for: focus) {
                            action(tabs ? "Volver a filas" : "Mostrar como pestañas",
                                   tabs ? "rectangle.split.1x2" : "macwindow.on.rectangle", "⌃ ⌥ T", .toggleTabs)
                        }
                        action("Ancho completo", "arrow.left.and.right", "⌥ ⇧ F", .fullWidth)
                            .disabled(!inGrid || (diagram?.count ?? 0) < 2)
                        action("Equilibrar ventanas", "rectangle.split.2x1", "⌥ ⇧ B", .balance)
                            .disabled(!inGrid || (diagram?.ids.count ?? 0) < 2)
                    }
                }
            }
            Divider()
            HStack {
                Button {
                    perform(.settings)
                } label: {
                    Label("Configuración…", systemImage: "gearshape")
                }
                .help("⌃⌥,")
                Spacer()
                Button("Salir") { perform(.command(.quit)) }.help("⌃⌥Q")
            }.controlSize(.small)
        }.padding(16).frame(width: trusted && available ? (diagram?.previewWidth ?? 300) + 32 : 332)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
            .fixedSize(horizontal: false, vertical: true)
    }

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
                            tile(item, size: cell.rect.size).id(item.id)
                                .position(x: cell.rect.midX, y: cell.rect.midY)
                        }
                    }
                    if let viewport = map.viewport(in: cells) {
                        Capsule().fill(accent).frame(width: viewport.upperBound - viewport.lowerBound, height: 3)
                            .position(x: (viewport.lowerBound + viewport.upperBound) / 2, y: size.height + 3)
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
                if let id = hover ?? focus, map.tabMode(for: id) == true {
                    Label("Pestañas", systemImage: "macwindow.on.rectangle").fixedSize()
                }
                Spacer()
                if let label = windows.first(where: { $0.id == (hover ?? focus) })?.name {
                    Text(label).lineLimit(1).foregroundStyle(.primary)
                }
            }.font(.caption).foregroundStyle(.secondary)
        }
    }

    private func tile(_ item: MenuWindow, size: CGSize) -> some View {
        let active = focus == item.id
        let edge = min(28, size.height - 11, size.width - 11)
        return Button {
            perform(.focus(item.record))
        } label: {
            VStack(spacing: 4) {
                if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: edge, height: edge) }
                if size.height > 58 && size.width > 55 {
                    Text(item.name).font(.caption.weight(.medium)).lineLimit(1)
                }
            }.padding(.horizontal, 3).frame(width: size.width - 5, height: size.height - 5)
                .background(
                    active ? accent.opacity(0.19) : Color.primary.opacity(hover == item.id ? 0.14 : 0.06),
                    in: RoundedRectangle(cornerRadius: 8)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8).strokeBorder(
                        active ? accent : Color.primary.opacity(hover == item.id ? 0.4 : 0.12),
                        lineWidth: active ? 2 : 1)
                )
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 ? item.id : nil }
            .help("Enfocar \(item.name)").accessibilityLabel(item.name)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    @State private var hoveredCommand: Command?

    private func action(_ label: String, _ icon: String, _ shortcut: String, _ command: Command) -> some View {
        Button {
            perform(.command(command))
        } label: {
            HStack {
                Image(systemName: icon).frame(width: 18)
                Text(label)
                Spacer()
                Text(shortcut).font(.caption).foregroundStyle(.secondary)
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
