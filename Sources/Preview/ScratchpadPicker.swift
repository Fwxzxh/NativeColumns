import AppKit
import SwiftUI

struct ScratchpadChoice: Identifiable {
    let id = UUID()
    let name: String
    let detail: String
    let icon: NSImage?
    let action: ScratchpadBar.Action
}

@MainActor
final class ScratchpadPicker: NSPanel {
    private var model: ScratchpadSelection?
    private weak var previousKey: NSWindow?
    private var completion: ((ScratchpadBar.Action?) -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        title = "Añadir al scratchpad"
        level = .init(rawValue: NSWindow.Level.floating.rawValue + 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
    }

    func present(choices: [ScratchpadChoice], completion: @escaping (ScratchpadBar.Action?) -> Void) {
        guard let screen = NSScreen.screens.first else { return }
        self.completion = completion
        previousKey = NSApp.keyWindow
        (previousKey as? ScratchpadShade)?.contentView?.isHidden = true
        let model = ScratchpadSelection(choices)
        self.model = model
        setFrame(screen.visibleFrame, display: false)
        let host = NSHostingView(rootView: ScratchpadPickerView(model: model) { [weak self] action in
            self?.closePicker(action)
        })
        host.sizingOptions = []
        contentView = host
        orderFrontRegardless()
        makeKey()
    }

    func closePicker(_ action: ScratchpadBar.Action? = nil) {
        guard let completion else { return }
        self.completion = nil
        orderOut(nil)
        contentView = nil
        model = nil
        if let shade = previousKey as? ScratchpadShade, shade.empty {
            shade.contentView?.isHidden = false
            if shade.isVisible { shade.makeKey() }
        }
        previousKey = nil
        completion(action)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let model {
            switch event.keyCode {
            case 53: closePicker(); return
            case 125: model.move(1); return
            case 126: model.move(-1); return
            case 36, 76:
                if !event.isARepeat, let action = model.current { closePicker(action) }
                return
            default: break
            }
        }
        super.sendEvent(event)
    }
}

@MainActor
final class ScratchpadSelection: ObservableObject {
    let choices: [ScratchpadChoice]
    @Published var query = "" { didSet { selected = 0 } }
    @Published private(set) var selected = 0
    private var pointer = NSEvent.mouseLocation

    // Reflow and keyboard scrolling can move a different row under a stationary pointer.
    func hover(_ index: Int, at location: CGPoint) {
        guard location != pointer else { return }
        pointer = location
        if selected != index { selected = index }
    }

    init(_ choices: [ScratchpadChoice]) { self.choices = choices }

    var results: [ScratchpadChoice] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? choices : choices.filter { $0.name.localizedStandardContains(term) }
    }

    var current: ScratchpadBar.Action? {
        let rows = results
        return rows.indices.contains(selected) ? rows[selected].action : nil
    }

    func move(_ step: Int) {
        let count = results.count
        guard count > 0 else { return }
        selected = (selected + step + count) % count
    }
}

private struct ScratchpadPickerView: View {
    @ObservedObject var model: ScratchpadSelection
    let finish: (ScratchpadBar.Action?) -> Void
    @State private var appeared = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var results: [ScratchpadChoice] { model.results }
    private var listHeight: CGFloat { CGFloat(min(6, max(2, model.choices.count))) * 54 }

    var body: some View {
        ZStack {
            Color.black.opacity(0.13).onTapGesture { finish(nil) }
            VStack(spacing: 0) {
                search
                Divider()
                HStack(spacing: 6) {
                    Text("Añadir al scratchpad").fontWeight(.semibold)
                    Text(results.count.formatted()).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.primary.opacity(0.07), in: Capsule())
                    Spacer()
                    key("↑")
                    key("↓")
                    Text("Elegir")
                }
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .padding(.horizontal, 20).padding(.vertical, 12)
                Group {
                    if results.isEmpty { empty } else { list }
                }
                .frame(height: listHeight).padding(.bottom, 10)
                Divider()
                footer
            }
            .frame(width: 506)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.82))
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.13)))
            .shadow(color: .black.opacity(0.25), radius: 28, y: 12)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.97)
            .opacity(appeared ? 1 : 0.82)
        }
        .onAppear {
            focused = true
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.12)) { appeared = true }
        }
    }

    private func key(_ label: String) -> some View {
        Text(label).font(.system(size: 11, weight: .medium))
            .frame(minWidth: 12, minHeight: 18).padding(.horizontal, 4)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.12)))
    }

    private var search: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Buscar aplicación", text: $model.query)
                .textFieldStyle(.plain).focused($focused)
            if !model.query.isEmpty {
                Button { model.query = ""; focused = true } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Limpiar búsqueda")
            }
            Button { finish(nil) } label: { key("esc") }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Volver al scratchpad")
        }
        .font(.system(size: 19)).padding(.horizontal, 20).frame(height: 62)
    }

    private var empty: some View {
        VStack(spacing: 7) {
            Image(systemName: model.choices.isEmpty ? "square.stack.3d.up" : "magnifyingglass")
                .font(.title).foregroundStyle(.secondary)
            Text(model.choices.isEmpty ? "Sin apps disponibles" : "Sin resultados").fontWeight(.semibold)
            Text(model.choices.isEmpty ? "Abre una app en este escritorio para añadirla." : "Prueba con otro nombre.")
                .foregroundStyle(.secondary).font(.callout)
        }.frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if case .terminal = model.current {
                Label("Se abrirá una sesión independiente.", systemImage: "terminal")
            } else {
                Label("Se añaden todas las ventanas de la app.", systemImage: "macwindow.on.rectangle")
            }
            Spacer()
            Button {
                if let action = model.current { finish(action) }
            } label: {
                HStack(spacing: 10) {
                    Text("Añadir").fontWeight(.medium)
                    Image(systemName: "return").font(.caption.bold())
                }.padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent).disabled(model.current == nil)
        }
        .font(.callout).foregroundStyle(.secondary)
        .padding(.horizontal, 18).frame(height: 52)
        .background(.primary.opacity(0.025))
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, choice in
                        row(choice, selected: model.selected == index)
                            .id(index)
                            .onContinuousHover { phase in
                                if case .active = phase { model.hover(index, at: NSEvent.mouseLocation) }
                            }
                    }
                }.padding(.horizontal, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: model.selected) { proxy.scrollTo(model.selected) }
            .onChange(of: model.query) { proxy.scrollTo(0, anchor: .top) }
        }
    }

    private func row(_ choice: ScratchpadChoice, selected: Bool) -> some View {
        Button { finish(choice.action) } label: {
            HStack(spacing: 12) {
                if let icon = choice.icon {
                    Image(nsImage: icon).resizable().frame(width: 36, height: 36)
                }
                Text(choice.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Spacer(minLength: 6)
                if case .favorite = choice.action {
                    Image(systemName: "star.fill").foregroundStyle(.yellow).help("Favorita")
                } else if case .terminal = choice.action {
                    Text("Nueva sesión").foregroundStyle(.secondary).font(.callout)
                }
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    .font(.system(size: 16)).opacity(selected ? 1 : 0)
            }
            .padding(.horizontal, 12).frame(height: 52).contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(selected ? 0.16 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor.opacity(selected ? 0.30 : 0)))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityHint(choice.detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
