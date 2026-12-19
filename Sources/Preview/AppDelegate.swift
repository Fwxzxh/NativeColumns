import AppKit

enum StartupError: String, Error {
    case journal = "No se pudo leer el respaldo de posiciones."
    case hotkeys = "No se pudieron reservar los atajos. Comprueba si otra app los usa."
    case configuration = "No se pudo leer configuration.json."
}

@MainActor
protocol ApplicationRuntime: AnyObject {
    func start(onQuit: @escaping () -> Void) throws(StartupError)
    func showPanel()
    func shutdown()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let runtime: any ApplicationRuntime
    private var running = false

    init(runtime: any ApplicationRuntime) {
        self.runtime = runtime
    }

    func start() throws(StartupError) {
        guard !running else { return }
        try runtime.start { NSApp.terminate(nil) }
        running = true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if running { runtime.showPanel() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // A failed startup must never flush an empty journal over an unreadable backup.
        guard running else { return }
        running = false
        runtime.shutdown()
    }
}
