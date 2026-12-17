// One override per process, shared by all its windows and consecutive retargets.
public struct MotionOverride<App: Hashable> {
    public private(set) var suspended: Set<App> = []
    public init(pending: Set<App> = []) { suspended = pending }

    public mutating func update(_ moving: Set<App>, enabled: (App) -> Bool,
                                setEnabled: (App, Bool) -> Bool) {
        for app in suspended.subtracting(moving) {
            // Keep failed restores pending so cleanup can retry them.
            if setEnabled(app, true) { suspended.remove(app) }
        }
        for app in moving.subtracting(suspended) where enabled(app) {
            if setEnabled(app, false) { suspended.insert(app) }
        }
    }
}
