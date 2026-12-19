import SwiftUI
import Columns

struct NavigatorSpace: Decodable, Sendable {
    let spaceNumber: Int
    let current: Bool
    let source: String
    let windows: [NavigatorItem]
}

struct NavigatorItem: Decodable, Sendable, Identifiable {
    let id: UInt32
    let spaceNumber: Int
    let app, bundle: String
    let column, tab, row: Int?
    let focused: Bool
    let selected: Bool?
    let visibility: WindowExposure

    var status: String {
        switch visibility {
        case .full: "Visible"
        case .partial: "Parcialmente visible"
        case .covered: "Cubierta"
        case .offscreen: "Fuera de pantalla"
        case .hiddenTab: "Pestaña oculta"
        case .inactiveSpace: "Otro escritorio"
        }
    }

    var position: String {
        var text = column.map { "Columna \($0)" } ?? "Sin columna"
        if let tab { text += " · Pestaña \(tab)" + (selected == true ? " activa" : "") }
        if let row { text += " · Fila \(row)" }
        return text
    }
}

struct NavigatorState {
    var spaces: [NavigatorSpace] = []
    var number = 0
    var query = ""
    var index = 0
    var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var results: [NavigatorItem] {
        if !searching { return spaces.first { $0.spaceNumber == number }?.windows ?? [] }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return spaces.flatMap(\.windows).filter {
            $0.app.localizedCaseInsensitiveContains(term) || $0.bundle.localizedCaseInsensitiveContains(term)
        }
    }

    mutating func select(_ space: Int) {
        guard let target = spaces.first(where: { $0.spaceNumber == space }) else { return }
        number = space
        query = ""
        index = target.windows.firstIndex(where: \.focused) ?? 0
    }

    mutating func step(_ delta: Int, desktop: Bool) {
        if desktop {
            guard let i = spaces.firstIndex(where: { $0.spaceNumber == number }) else { return }
            select(spaces[(i + delta + spaces.count) % spaces.count].spaceNumber)
        } else {
            let count = results.count
            if count > 0 { index = (index + delta + count) % count }
        }
    }
}

@MainActor final class Navigator: NSPanel {
    static let shared = Navigator()
    static func dismissIfOpen() { if shared.isVisible { shared.dismiss() } }
    private let model = Model()
    private var generation = 0
    override var canBecomeKey: Bool { true }

    @MainActor final class Model: ObservableObject {
        @Published var state = NavigatorState()
        @Published var error: String?
        @Published var loading = false
    }

    private init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 760, height: 450),
                   styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        title = "Navegador de ventanas"
        level = .popUpMenu
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
    }

    func toggle() { isVisible ? dismiss() : showPanel() }

    func dismiss() {
        generation += 1
        orderOut(nil)
        contentView = nil
        model.state = NavigatorState()
    }

    override func resignKey() {
        super.resignKey()
        if isVisible { dismiss() }
    }

    func showPanel() {
        generation += 1
        let request = generation
        let panelID = windowNumber
        model.state = NavigatorState()
        model.loading = true
        model.error = nil
        contentView = NSHostingView(rootView: NavigatorView(model: model))
        center()
        makeKeyAndOrderFront(nil)
        Task {
            defer { if request == generation { model.loading = false } }
            do {
                let spaces = try await Task.detached {
                    let reply = try LocalCLI.run(["--navigator-index", String(panelID)])
                    guard reply.ok else { throw AgentError("overview", reply.message) }
                    return try JSONDecoder().decode([NavigatorSpace].self, from: reply.data)
                }.value
                guard request == generation else { return }
                let query = model.state.query
                model.state.spaces = spaces
                model.state.select(spaces.first(where: \.current)?.spaceNumber ?? 0)
                if !query.isEmpty { model.state.query = query; model.state.index = 0 }
            } catch {
                if request == generation { model.error = (error as? AgentError)?.message ?? "No se pudo leer la distribución." }
            }
        }
    }

    func visit(_ number: Int, id: UInt32? = nil) {
        let arguments = ["focus", "--space", String(number)] + (id.map { ["--id", String($0)] } ?? [])
        dismiss()
        let request = generation
        Task {
            let reply = try? await Task.detached { try LocalCLI.run(arguments) }.value
            guard request == generation, reply?.ok != true else { return }
            showPanel()
            model.error = reply?.message ?? "No se pudo cambiar el foco."
        }
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown else { super.sendEvent(event); return }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags == .command, let digit = Int(event.charactersIgnoringModifiers ?? "") {
            model.state.select(digit == 0 ? 10 : digit)
            return
        }
        guard flags.isEmpty || (flags == .shift && event.keyCode == 48) else { super.sendEvent(event); return }
        switch event.keyCode {
        case 53: dismiss()
        case 123 where !model.state.searching, 124 where !model.state.searching:
            model.state.step(event.keyCode == 123 ? -1 : 1, desktop: true)
        case 125, 126, 48:
            model.state.step(event.keyCode == 126 || flags.contains(.shift) ? -1 : 1, desktop: false)
        case 36, 76:
            let state = model.state
            let items = state.results
            if items.indices.contains(state.index) {
                let item = items[state.index]
                visit(item.spaceNumber, id: item.id)
            } else if !state.searching && state.number > 0 { visit(state.number) }
        default: super.sendEvent(event)
        }
    }
}

private struct NavigatorSearch: NSViewRepresentable {
    @Binding var text: String

    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, window.isKeyWindow else { return }
                window.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let text: Binding<String>
        init(_ text: Binding<String>) { self.text = text }
        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { text.wrappedValue = field.stringValue }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($text) }
    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.delegate = context.coordinator
        field.placeholderString = "Buscar una app en todos los escritorios"
        field.setAccessibilityIdentifier("nativecolumns.search")
        field.setAccessibilityLabel("Buscar una aplicación")
        field.isBordered = false
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 16)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
    }
}

private struct NavigatorView: View {
    @ObservedObject var model: Navigator.Model


    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "magnifyingglass")
                NavigatorSearch(text: Binding(
                    get: { model.state.query },
                    set: { model.state.query = $0; model.state.index = 0 }
                )).frame(height: 26)
                Button("Actualizar", systemImage: "arrow.clockwise") { Navigator.shared.showPanel() }
                Button("Cerrar", systemImage: "xmark") { Navigator.shared.dismiss() }
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
            desktops
            if let error = model.error { Text(error).foregroundStyle(.orange) }
            Divider()
            if model.loading {
                ProgressView("Leyendo escritorios…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.state.results.isEmpty {
                Text(model.state.searching ? "Sin coincidencias" : "Sin ventanas disponibles")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                windows
            }
            Divider()
            Text("← →  Escritorio     ⌘1…0  Ir al 1…10     ↑ ↓  Seleccionar     ↩  Enfocar     Esc  Cerrar")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(20).frame(width: 760, height: 450)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.quaternary))

    }

    private var desktops: some View {
        HStack {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(model.state.spaces, id: \.spaceNumber) { space in
                            let n = space.spaceNumber
                            let active = !model.state.searching && n == model.state.number
                            Button { model.state.select(n) } label: {
                                Text("\(n)").monospacedDigit().frame(width: 36, height: 28)
                                    .background(active ? Color.accentColor.opacity(0.3) : Color.secondary.opacity(0.1),
                                                in: RoundedRectangle(cornerRadius: 7))
                                    .overlay(alignment: .bottom) { if space.current { Capsule().frame(width: 12, height: 2) } }
                            }.buttonStyle(.plain).id(n)
                                .accessibilityIdentifier("nativecolumns.space.\(n)")
                                .accessibilityLabel("Escritorio \(n)\(space.current ? ", actual" : ""), \(space.windows.count) ventanas")
                                .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                }.onChange(of: model.state.number, initial: true) { _, n in proxy.scrollTo(n) }
            }
            if !model.state.searching && model.state.number > 0 {
                Button("Ir al escritorio \(model.state.number)") { Navigator.shared.visit(model.state.number) }
                    .accessibilityIdentifier("nativecolumns.visit")
            }
        }.frame(height: 30)
    }

    private var windows: some View {
        let items = model.state.results
        let groups = Dictionary(grouping: items.indices) { i in
            model.state.searching ? items[i].spaceNumber : items[i].column ?? Int.max
        }
        return ScrollViewReader { proxy in
            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(groups.keys.sorted(), id: \.self) { key in
                        let name = model.state.searching ? "Escritorio \(key)" : key == Int.max ? "Sin columna" : "Columna \(key)"
                        VStack(alignment: .leading, spacing: 8) {
                            Text(name).font(.headline)
                            ForEach(groups[key] ?? [], id: \.self) { i in
                                card(items[i], active: model.state.index == i).id(i)
                            }
                        }.accessibilityElement(children: .contain).accessibilityLabel(name)
                            .accessibilityIdentifier("nativecolumns.\(model.state.searching ? "results" : "column").\(key == Int.max ? 0 : key)")
                    }
                }.padding(2)
            }.onChange(of: model.state.index, initial: true) { _, i in proxy.scrollTo(i) }
             .onChange(of: model.state.number) { proxy.scrollTo(model.state.index) }
             .onChange(of: model.state.query) { proxy.scrollTo(model.state.index) }
        }
    }

    private func card(_ item: NavigatorItem, active: Bool) -> some View {
        Button { Navigator.shared.visit(item.spaceNumber, id: item.id) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundle) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24)
                    }
                    Text(item.app).font(.headline).lineLimit(1)
                    Spacer()
                    if item.focused { Image(systemName: "scope") }
                }
                Text(item.position).font(.callout)
                Text("\(item.status) · #\(item.id)").font(.caption).foregroundStyle(.secondary)
            }.padding(10).frame(width: 222, alignment: .leading)
                .background(active ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(active ? Color.accentColor : Color.clear))
        }.buttonStyle(.plain)
            .accessibilityIdentifier("nativecolumns.window.\(item.spaceNumber).\(item.id)")
            .accessibilityLabel("\(item.app), ventana \(item.id), escritorio \(item.spaceNumber), \(item.position), \(item.status)\(item.focused ? ", con foco" : "")")
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}
