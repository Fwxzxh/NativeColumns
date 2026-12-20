import SwiftUI

@MainActor final class MenuLab: NSObject, ObservableObject, NSWindowDelegate {
    private static var process: Process?

    static func open() {
        if let process, process.isRunning {
            NSRunningApplication(processIdentifier: process.processIdentifier)?.activate()
            return
        }
        guard let url = Bundle.main.executableURL else { return }
        do {
            process = try Process.run(url, arguments: ["--menu-lab"])
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @Published var motion = MenuMotion()
    @Published var playing = true
    @Published var hideNumber = false
    @Published private(set) var current = 1
    private let reference = MenuPreview()
    private let variant = MenuPreview()
    private let route = [1, 4, 1, 10, 4, 5, 6, 4]
    private var step = 0
    private var burst: Task<Void, Never>?

    static func run() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let lab = MenuLab()
        lab.reference.configure("A · Anterior", fixedWidth: true)
        lab.variant.configure("B · Actual · Deslizamiento directo", fixedWidth: true)
        lab.show(1)
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = "NativeColumns · Laboratorio de movimiento"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.delegate = lab
        let view = NSHostingView(rootView: LabControls(lab: lab))
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.center()
        panel.orderFrontRegardless()
        let timer = Timer(timeInterval: 1.6, repeats: true) { [weak lab] _ in
            MainActor.assumeIsolated {
                guard let lab, lab.playing else { return }
                lab.step = (lab.step + 1) % lab.route.count
                lab.show(lab.route[lab.step])
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        withExtendedLifetime(panel) { app.run() }
        exit(0)
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }

    private func show(_ n: Int) {
        current = n
        reference.show(n, motion: MenuMotion(diagramMS: 300, landingOnly: false), hideNumber: hideNumber)
        variant.show(n, motion: motion, hideNumber: hideNumber)
    }

    func play(_ sequence: [Int], interval: Int = 135) {
        playing = false
        burst?.cancel()
        burst = Task {
            for n in sequence {
                guard !Task.isCancelled else { return }
                show(n)
                try? await Task.sleep(for: .milliseconds(interval))
            }
        }
    }

    func toggle() {
        burst?.cancel()
        playing.toggle()
    }
}

private struct LabControls: View {
    @ObservedObject var lab: MenuLab

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Escritorio \(lab.current)").font(.title2.bold()).monospacedDigit()
                Spacer()
                Button(lab.playing ? "Pausar" : "Reproducir") { lab.toggle() }
            }
            Text("A muestra el recorrido completo. B muestra solo el frenado al llegar al escritorio. Pasa el cursor por cada indicador para identificarlo.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                ForEach([1, 4, 10, 5, 6], id: \.self) { n in
                    Button("\(n)") { lab.play([n]) }
                }
                Spacer()
                Button("1 → 4 → 1") { lab.play([1, 4, 1], interval: 900) }
            }
            HStack {
                Button("Salto largo") { lab.play([1, 10, 1], interval: 900) }
                Button("Invertir a mitad") { lab.play([1, 4, 1]) }
            }
            Divider()
            Text("B   ·   Ajustes para el siguiente cambio").font(.headline)
            slider("Duración", $lab.motion.diagramMS, 100...650, 10, "ms")
            slider("Frenado", $lab.motion.landingBraking, 0.32...0.95, 0.01, "%", 100)
            Toggle("Ocultar número", isOn: $lab.hideNumber)
                .onChange(of: lab.hideNumber) { _, _ in lab.play([lab.current]) }
            Divider()
            HStack {
                Button("Restablecer") { lab.motion = MenuMotion() }
                Spacer()
                Button("Cerrar laboratorio") { NSApp.terminate(nil) }.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width: 412)
    }

    func slider(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                _ step: Double, _ unit: String, _ scale: Double = 1) -> some View {
        HStack {
            Text(label).frame(width: 94, alignment: .leading)
            Slider(value: value, in: range, step: step).accessibilityLabel(label)
            Text("\(Int((value.wrappedValue * scale).rounded())) \(unit)")
                .monospacedDigit().frame(width: 62, alignment: .trailing)
        }
    }
}
