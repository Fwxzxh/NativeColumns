import AppKit

@MainActor
final class WindowObserverRegistry {
    enum Event: Equatable {
        case focusChanged(pid_t?)
        case titleChanged(pid_t, AXUIElement?)
        case created
        case visibilityChanged

        init(notification: String, pid: pid_t, element: AXUIElement? = nil, owner: () -> pid_t?) {
            switch notification {
            case kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification:
                self = .focusChanged(owner())
            case kAXTitleChangedNotification: self = .titleChanged(pid, element)
            case kAXWindowCreatedNotification: self = .created
            default: self = .visibilityChanged
            }
        }
    }

    typealias Cancel = @MainActor () -> Void
    typealias Subscribe = @MainActor (pid_t, Subscription) -> Cancel?

    // AX stores an unretained context. Keep it alive until the source is detached.
    @MainActor final class Subscription {
        fileprivate let pid: pid_t
        fileprivate init(pid: pid_t) { self.pid = pid }
        fileprivate var receive: ((Event) -> Void)?
        fileprivate var cancel: Cancel?

        func send(_ event: Event) { receive?(event) }

        fileprivate func stop() {
            receive = nil
            cancel?()
            cancel = nil
        }
    }

    private let subscribe: Subscribe
    private let receive: (Event) -> Void
    private var subscriptions: [pid_t: Subscription] = [:]

    init(subscribe: @escaping Subscribe = WindowObserverRegistry.observe, receive: @escaping (Event) -> Void) {
        self.subscribe = subscribe
        self.receive = receive
    }

    isolated deinit {
        for subscription in subscriptions.values { subscription.stop() }
    }

    func update(owners: Set<pid_t>) {
        for pid in Set(subscriptions.keys).subtracting(owners) {
            subscriptions.removeValue(forKey: pid)?.stop()
        }
        for pid in owners where subscriptions[pid] == nil {
            let subscription = Subscription(pid: pid)
            guard let cancel = subscribe(pid, subscription) else { continue }
            subscription.cancel = cancel
            subscription.receive = receive
            subscriptions[pid] = subscription
        }
    }

    private static func observe(_ pid: pid_t, subscription: Subscription) -> Cancel? {
        var value: AXObserver?
        guard AXObserverCreate(pid, { _, element, notification, context in
            guard let context else { return }
            MainActor.assumeIsolated {
                let subscription = Unmanaged<Subscription>.fromOpaque(context).takeUnretainedValue()
                subscription.send(Event(notification: notification as String, pid: subscription.pid, element: element) {
                    var owner: pid_t = 0
                    return AXUIElementGetPid(element, &owner) == .success ? owner : nil
                })
            }
        }, &value) == .success, let observer = value else { return nil }
        let root = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(subscription).toOpaque()
        var registered = false
        for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowCreatedNotification,
                     kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
                     kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification] {
            if AXObserverAddNotification(observer, root, name as CFString, context) == .success { registered = true }
        }
        guard registered else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        return { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
    }
}
