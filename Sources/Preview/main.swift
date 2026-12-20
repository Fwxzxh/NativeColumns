import AppKit
import Columns

let startup = Array(CommandLine.arguments.dropFirst())
if startup == ["--menu-lab"] { MenuLab.run() }
#if DEBUG
if startup == ["--preview-menu"] { MenuPreview.run() }
#endif
if startup == ["mcp"] || startup == ["mcp", "--read-only"] {
    var server = AgentServer(readOnly: startup.count == 2)
    server.run()
}

let debugging = CommandLine.arguments.dropFirst().first == "--debug"
let diagnostic = debugging ? DiagnosticCommand(Array(CommandLine.arguments.dropFirst(2))) : nil
if debugging && diagnostic == nil {
    Diagnostics.output(["error": "invalidArguments", "commands": DiagnosticCommand.usage], code: 2)
}
if let diagnostic, diagnostic == .help || diagnostic == .layout { Diagnostics.run(diagnostic) }

// Launch via open so macOS evaluates the installed app independently of Terminal.
if CommandLine.arguments.dropFirst().first == "--check-accessibility" {
    print(AXIsProcessTrusted() ? "authorized" : "not-authorized")
    exit(0)
}

// Read only. SkyLight is private, so refuse to guess a Space if any symbol is missing.
typealias Connection = @convention(c) () -> Int32
typealias Screens = @convention(c) (Int32) -> Unmanaged<CFArray>?
typealias Membership = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
      let connection = dlsym(lib, "SLSMainConnectionID"),
      let screens = dlsym(lib, "SLSCopyManagedDisplaySpaces"),
      let membership = dlsym(lib, "SLSCopySpacesForWindows")
else {
    if debugging { Diagnostics.fail("skyLightUnavailable") }
    print("SkyLight unavailable")
    exit(1)
}
let cid = unsafeBitCast(connection, to: Connection.self)()
let readDisplays = unsafeBitCast(screens, to: Screens.self)
let lookup = unsafeBitCast(membership, to: Membership.self)
if let diagnostic { Diagnostics.run(diagnostic) }
let agentArguments = Array(CommandLine.arguments.dropFirst())
if let group = agentArguments.first,
   !["--config", "--watch", "--manage", "--check-hotkeys"].contains(group),
   !group.hasPrefix("-psn_"), !group.hasPrefix("-NS") {
    AgentCLI.run(agentArguments)
}
if CommandLine.arguments.dropFirst().first == "--config" { Configuration.cli(Array(CommandLine.arguments.dropFirst(2))) }
var strips: [UInt64: Strip] = [:]

@MainActor enum Inspector { static func preview() {
    guard let desktop = Desktop.current() else { print("Se requiere un monitor y un escritorio normal."); return }
    let space = desktop.id
    let config = (try? Configuration.load()) ?? WorkspaceConfig()
    let gaps = config.gaps
    Window.rules = config.rules ?? []
    var widths: [UInt32: Int] = [:]
    Window.gaps = gaps
    var names: [UInt32: String] = [:]
    var sizes: [UInt32: CGSize] = [:]
    var ids: [UInt32] = []
    if AXIsProcessTrusted() {
        for window in Window.scan(desktop) {
            names[window.id] = window.app.localizedName
            sizes[window.id] = window.minimum
            widths[window.id] = window.initialWidth
            ids.append(window.id)
        }
    } else {
        print("Estimación sin Accesibilidad · faltan datos sobre diálogos y paneles")
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
            as? [[String: Any]] ?? []
        for row in rows {
            guard row["kCGWindowLayer"] as? Int == 0, let id = row["kCGWindowNumber"] as? UInt32,
                  let pid = row["kCGWindowOwnerPID"] as? Int32,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  let bounds = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.intersects(desktop.area),
                  desktop.contains(id) else { continue }
            let facts = WindowFacts(app.bundleIdentifier ?? "")
            let min = AppSizeConstraints.minimum(facts.bundle)
            guard WindowRules.classify(facts).mode == .deferred,
                  frame.width >= min.width, frame.height >= min.height else { continue }
            names[id] = app.localizedName
            sizes[id] = min
            ids.append(id)
        }
    }
    strips[space, default: Strip()].update(windows: ids, focused: ids.first, initialWidths: widths)
    print("Space \(space) · solo lectura · \(ids.count) ventanas")
    guard var strip = strips[space], let first = ids.first else { return }
    let frames = strip.scroll(in: gaps.container(desktop.area), minimums: sizes, focus: first, gap: gaps.spacing)
    strips[space] = strip
    for id in strip.order {
        print(names[id] ?? "?", id, frames[id].map { String(describing: $0) } ?? "fuera de vista")
    }
}
}
if Bundle.main.bundleIdentifier == nil { Inspector.preview() }
if CommandLine.arguments.contains("--watch") {
    let observer = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
    ) { _ in Task { @MainActor in Inspector.preview() } }
    withExtendedLifetime(observer) { RunLoop.main.run() }
}
if CommandLine.arguments.contains("--manage") || Bundle.main.bundleIdentifier == "local.nativecolumns.manager" {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let manager = Manager()
    if CommandLine.arguments.contains("--check-hotkeys") {
        let system = NativeKeys.read()
        print("Mission Control",system.spaces.count,"reservados",system.reserved.count)
        for shortcut in KeyboardModel().bindings where system.reserved.contains(shortcut.chord) { print("Reservado",shortcut.title) }
        for target in SpaceTarget.allCases where system.reserved.contains(target.proposed) { print("Reservado",target.name) }
        guard manager.registerKeys(), manager.checkFloatingKey() else { print("Atajo ocupado"); exit(2) }
        manager.navigation(true)
        manager.navigation(false)
        manager.navigation(true)
        print("Envío disponibles",manager.checkSendKeys(),"de",SpaceTarget.allCases.count)
        guard manager.registeredCount == Command.allCases.count else { print("Atajo ocupado"); exit(2) }
        print("\(manager.registeredCount) de \(Command.allCases.count) atajos disponibles")
        exit(0)
    }
    let delegate = AppDelegate(runtime: manager)
    application.delegate = delegate
    do { try delegate.start() }
    catch {
        let alert = NSAlert()
        alert.messageText = error.rawValue
        alert.runModal()
        exit(1)
    }
    withExtendedLifetime(delegate) { application.run() }
}
