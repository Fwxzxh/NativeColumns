import AppKit
import Columns

enum AutoQuery: String, Codable { case show, clear, on, off }

struct AutoReport: Codable {
    struct Capture: Codable {
        let window: UInt32
        let trigger: String
        let start: Double
        var end: Double?
        var polls = 0
        var errors = 0
        var observations: [AgentCLI.Observation] = []
        var manager: [TraceReply.Event]
        var dropped = 0
    }
    let enabled: Bool
    let observing: Bool
    let captures: [Capture]
}

// Keep this independent of the manual trace. Only Ardia metadata is retained.
@MainActor final class PasskeyCapture: NSObject {
    static let shared = PasskeyCapture(defaults: .standard)
    private let defaults: UserDefaults
    private(set) var enabled: Bool

    init(defaults: UserDefaults) {
        self.defaults = defaults
        enabled = !defaults.bool(forKey: "disablePasskeyTrace")
        super.init()
    }

    var navigating: () -> Bool = { false }
    private var observers = [pid_t: AXObserver]()
    private var recent = [TraceReply.Event]()
    private var captures = [AutoReport.Capture]()
    private var seen = [UInt32]()
    private var probe: Task<Void, Never>?
    private var sampling: Task<Void, Never>?
    private var generation = 0
    private var recentExpiry: DispatchWorkItem?

    func start() {
        ZOrderTrace.shared.managerRunning = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(self, selector: #selector(changed(_:)), name: name, object: nil)
        }
        refresh()
    }

    @objc private func changed(_ notification: Notification) {
        guard enabled, let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier?.lowercased() == WindowRules.ardia else { return }
        // Returning to an observed browser is not a window opening. Its AX
        // creation observer still handles new panels during keyboard slides.
        if notification.name == NSWorkspace.didActivateApplicationNotification,
           observers[app.processIdentifier] != nil, navigating() { return }
        refresh()
    }

    func refresh() {
        let pids = enabled && AXIsProcessTrusted() ? running() : []
        for pid in Set(observers.keys).subtracting(pids) {
            if let observer = observers.removeValue(forKey: pid) {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            }
        }
        for pid in pids where observers[pid] == nil {
            var observer: AXObserver?
            guard AXObserverCreate(pid, { _,_,_,_ in
                MainActor.assumeIsolated { PasskeyCapture.shared.checkOpening() }
            }, &observer) == .success, let observer else { continue }
            let app = AXUIElementCreateApplication(pid)
            guard AXObserverAddNotification(observer, app, kAXWindowCreatedNotification as CFString, nil) == .success
                else { continue }
            observers[pid] = observer
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        if !pids.isEmpty { checkOpening() }
    }

    private func running() -> Set<pid_t> {
        Set(NSRunningApplication.runningApplications(withBundleIdentifier: WindowRules.ardia).map(\.processIdentifier))
    }

    // Also cover floating desktops and higher layers that the tiling scan omits.
    // Retry after the opening animation, without continuous idle polling.
    private func checkOpening() {
        guard enabled else { return }
        probe?.cancel()
        probe = Task {
            for delay in [0, 80, 250] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                guard !Task.isCancelled else { return }
                let pids = running()
                let space = SpaceInfo.list().first(where: \.current)?.number
                let sample = await Task.detached(priority: .utility) {
                    try? AgentCLI.sampleOrder(WindowRules.ardia, pids: pids, space: space, previous: [])
                }.value
                guard !Task.isCancelled, let sample else { return }
                if let panel = sample.order.windows.first(where: { $0.passkeySize && !seen.contains($0.id) }) {
                    trigger(panel.id, reason: "size", initial: sample)
                    return
                }
            }
        }
    }

    func record(_ event: TraceReply.Event) {
        guard enabled else { return }
        recent.removeAll { event.time - $0.time > 3 }
        if recent.count == 64 { recent.removeFirst() }
        recent.append(event)
        recentExpiry?.cancel()
        let expiry = DispatchWorkItem { [weak self] in self?.recent.removeAll() }
        recentExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: expiry)
        if sampling != nil {
            let i = captures.count - 1
            if captures[i].manager.count == 256 { captures[i].dropped += 1 }
            else { captures[i].manager.append(event) }
        }
    }

    func trigger(_ window: UInt32, reason: String, initial: AgentCLI.Observation? = nil) {
        guard enabled, !seen.contains(window) else { return }
        if seen.count == 64 { seen.removeFirst() }
        seen.append(window)
        let now = initial?.time ?? CACurrentMediaTime()
        if sampling != nil {
            sampling?.cancel()
            captures[captures.count - 1].end = now
        }
        generation += 1
        let token = generation
        if captures.count == 3 { captures.removeFirst() }
        captures.append(.init(window: window, trigger: reason, start: now,
                              manager: recent.filter { now - $0.time <= 3 }))
        let i = captures.count - 1
        if let initial {
            captures[i].polls = 1
            captures[i].observations.append(initial)
        }
        sampling = Task {
            while CACurrentMediaTime() - now < 15 {
                guard token == generation else { return }
                let pids = running()
                let space = SpaceInfo.list().first(where: \.current)?.number
                let last = captures[i].observations.last
                let previous = last?.order.windows.map(\.id) ?? []
                let sample = await Task.detached(priority: .utility) {
                    try? AgentCLI.sampleOrder(WindowRules.ardia, pids: pids, space: space, previous: previous)
                }.value
                guard token == generation else { return }
                captures[i].polls += 1
                if let sample {
                    if last?.matches(sample) != true { captures[i].observations.append(sample) }
                } else { captures[i].errors += 1 }
                try? await Task.sleep(for: .milliseconds(30))
            }
            guard token == generation else { return }
            captures[i].end = CACurrentMediaTime()
            sampling = nil
        }
    }

    func handle(_ query: AutoQuery) -> AutoReport {
        if query == .clear || query == .off {
            generation += 1
            probe?.cancel()
            sampling?.cancel()
            sampling = nil
            captures.removeAll()
            recentExpiry?.cancel()
            recent.removeAll()
        }
        if query == .on || query == .off {
            enabled = query == .on
            defaults.set(!enabled, forKey: "disablePasskeyTrace")
            refresh()
        }
        return AutoReport(enabled: enabled, observing: !observers.isEmpty, captures: captures)
    }
}
