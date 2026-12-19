import AppKit
import Testing
@testable import Preview

@MainActor private final class TestRuntime: ApplicationRuntime {
    var failure: StartupError?
    var starts = 0
    var shutdowns = 0

    func start(onQuit: @escaping () -> Void) throws(StartupError) {
        starts += 1
        if let failure { throw failure }
    }

    func showPanel() {}
    func shutdown() { shutdowns += 1 }
}

@MainActor @Test func failedStartupNeverFlushesRuntimeState() {
    for failure in [StartupError.journal, .configuration, .hotkeys] {
        let runtime = TestRuntime()
        runtime.failure = failure
        let delegate = AppDelegate(runtime: runtime)
        do {
            try delegate.start()
            Issue.record("Expected startup to fail")
        } catch { #expect(error == failure) }
        delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect(runtime.shutdowns == 0)
    }
}

@MainActor @Test func applicationStartsAndFlushesOnlyOnce() throws {
    let runtime = TestRuntime()
    let delegate = AppDelegate(runtime: runtime)
    try delegate.start()
    try delegate.start()
    #expect(runtime.starts == 1)
    let notification = Notification(name: NSApplication.willTerminateNotification)
    delegate.applicationWillTerminate(notification)
    delegate.applicationWillTerminate(notification)
    #expect(runtime.shutdowns == 1)
}
