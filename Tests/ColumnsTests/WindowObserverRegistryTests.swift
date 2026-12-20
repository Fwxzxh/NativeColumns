import AppKit
import Testing
@testable import Preview

@MainActor @Test func windowObserversKeepExistingOwnersAndIgnoreRetiredSources() throws {
    var sources: [pid_t: WindowObserverRegistry.Subscription] = [:]
    var starts: [pid_t: Int] = [:]
    var stops: [pid_t: Int] = [:]
    var events: [WindowObserverRegistry.Event] = []
    let registry = WindowObserverRegistry(subscribe: { pid, source in
        starts[pid, default: 0] += 1
        sources[pid] = source
        return { stops[pid, default: 0] += 1 }
    }, receive: { events.append($0) })
    registry.update(owners: [1, 2])
    let previous = try #require(sources[1])
    previous.send(.created)
    registry.update(owners: [2])
    registry.update(owners: [1, 2])
    previous.send(.titleChanged(1, nil))
    sources[1]?.send(.focusChanged(1))
    #expect(events == [.created, .focusChanged(1)])
    #expect(starts == [1: 2, 2: 1])
    #expect(stops == [1: 1])
    registry.update(owners: [])
    registry.update(owners: [])
    #expect(stops == [1: 2, 2: 1])
}

@MainActor @Test func failedWindowObservationRetriesOnNextUpdateAndStopsOnRelease() {
    var attempts = 0
    var stops = 0
    var registry: WindowObserverRegistry? = WindowObserverRegistry(subscribe: { _, _ in
        attempts += 1
        guard attempts > 1 else { return nil }
        return { stops += 1 }
    }, receive: { _ in })
    registry?.update(owners: [7])
    registry?.update(owners: [7])
    registry?.update(owners: [7])
    #expect(attempts == 2)
    registry = nil
    #expect(stops == 1)
}

@MainActor @Test func windowNotificationsOnlyQueryOwnerForFocus() {
    var queries = 0
    func event(_ name: String) -> WindowObserverRegistry.Event {
        .init(notification: name, pid: 7) { queries += 1; return 42 }
    }
    #expect(event(kAXFocusedWindowChangedNotification) == .focusChanged(42))
    #expect(event(kAXMainWindowChangedNotification) == .focusChanged(42))
    #expect(event(kAXWindowCreatedNotification) == .created)
    #expect(event(kAXTitleChangedNotification) == .titleChanged(7, nil))
    #expect(event(kAXUIElementDestroyedNotification) == .visibilityChanged)
    #expect(event(kAXWindowMiniaturizedNotification) == .visibilityChanged)
    #expect(event(kAXWindowDeminiaturizedNotification) == .visibilityChanged)
    #expect(queries == 2)
}
