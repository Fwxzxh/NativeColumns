import AppKit
import Columns

@MainActor
final class EnhancedUI {
    static let shared = EnhancedUI()
    private static let key = "AXEnhancedUserInterface"
    private var state = MotionOverride<NSRunningApplication>()
    private var retry: DispatchWorkItem?

    private static func element(_ app: NSRunningApplication) -> AXUIElement {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.05)
        return element
    }

    private static func enabled(_ app: NSRunningApplication) -> Bool {
        !app.isTerminated && attribute(element(app), key) as? Bool == true
    }

    // A timeout is ambiguous. Record the original state before writing and
    // only forget it after confirming restoration on the same process.
    private static let pendingKey = "pendingEnhancedUI"
    private static var pending: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: pendingKey) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: pendingKey) }
    }

    func recover() {
        guard AXIsProcessTrusted(), !Self.pending.isEmpty else { return }
        var apps: Set<NSRunningApplication> = []
        for (key, launch) in Self.pending {
            guard let pid = Int32(key), let app = NSRunningApplication(processIdentifier: pid),
                  app.launchDate?.timeIntervalSinceReferenceDate == launch else {
                Self.pending[key] = nil
                continue
            }
            apps.insert(app)
        }
        state = MotionOverride(pending: apps)
        update()
    }

    private static func write(_ app: NSRunningApplication, _ enabled: Bool) -> Bool {
        let pid = String(app.processIdentifier)
        guard !app.isTerminated, let launch = app.launchDate else {
            if enabled { pending[pid] = nil }
            return enabled
        }
        let ax = element(app)
        AXUIElementSetMessagingTimeout(ax, 0.25)
        if enabled {
            guard let current = attribute(ax, key) as? Bool else { return false }
            if current {
                pending[pid] = nil
                return true
            }
        } else {
            pending[pid] = launch.timeIntervalSinceReferenceDate
        }
        let value = enabled ? kCFBooleanTrue! : kCFBooleanFalse!
        _ = AXUIElementSetAttributeValue(ax, key as CFString, value)
        let current = attribute(ax, key) as? Bool
        if current == true { pending[pid] = nil }
        if current != enabled { Performance.shared.enhancedFailures += 1 }
        else if enabled { Performance.shared.enhancedRestores += 1 }
        else { Performance.shared.enhancedPauses += 1 }
        // Unknown after a pause must also schedule a restore check.
        return enabled ? current == true : current != true
    }

    func update(_ apps: Set<NSRunningApplication> = [], retries: Int = 3) {
        retry?.cancel()
        retry = nil
        let moving = NSWorkspace.shared.isVoiceOverEnabled ? [] : apps
        state.update(moving, enabled: Self.enabled, setEnabled: Self.write)
        guard moving.isEmpty, !state.suspended.isEmpty, retries > 0 else { return }
        let work = DispatchWorkItem { [weak self] in self?.update(retries: retries - 1) }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    func warnings(_ windows: [Window], diagram: Diagram?) -> [String] {
        guard let diagram, diagram.count > 1 else { return [] }
        let ids = Set(diagram.ids)
        let apps = Set(windows.filter { ids.contains($0.id) }.map(\.app))
        return apps.compactMap { app in
            guard state.suspended.contains(app) || Self.enabled(app) else { return nil }
            return app.localizedName ?? "App"
        }.sorted()
    }
}
