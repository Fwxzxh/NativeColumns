import Dispatch
import Testing
@testable import Preview

@MainActor private final class ManualQueue {
    var actions: [DeferredWork.Action] = []
    var items: [DispatchWorkItem] = []
    var delays: [DispatchTimeInterval] = []

    func submit(_ delay: DispatchTimeInterval, _ action: @escaping DeferredWork.Action) -> DispatchWorkItem {
        let item = DispatchWorkItem {}
        items.append(item)
        actions.append(action)
        delays.append(delay)
        return item
    }
}

@MainActor @Test func obsoleteCallbackCannotClearReplacement() {
    let queue = ManualQueue()
    let work = DeferredWork(submit: queue.submit)
    var calls = 0
    work.schedule(after: .milliseconds(400)) { Issue.record("Superseded task ran") }
    work.schedule(after: .milliseconds(0)) { calls += 1 }
    #expect(queue.items[0].isCancelled)
    #expect(queue.delays == [.milliseconds(400), .milliseconds(0)])
    queue.actions[0]()
    #expect(work.isPending)
    #expect(calls == 0)
    queue.actions[1]()
    queue.actions[1]()
    #expect(calls == 1)
    #expect(!work.isPending)
}

@MainActor @Test func cancellingLayoutLeavesIndependentScanPending() {
    let queue = ManualQueue()
    let layout = DeferredWork(submit: queue.submit)
    let scan = DeferredWork(submit: queue.submit)
    var scanned = false
    layout.schedule(after: .milliseconds(65)) { Issue.record("Cancelled task ran") }
    scan.schedule(after: .milliseconds(210)) { scanned = true }
    layout.cancel()
    layout.cancel()
    queue.actions[0]()
    #expect(!layout.isPending)
    #expect(queue.items[0].isCancelled)
    #expect(scan.isPending)
    #expect(!queue.items[1].isCancelled)
    queue.actions[1]()
    #expect(scanned)
}

@MainActor @Test func callbackCanScheduleAnotherRetry() {
    let queue = ManualQueue()
    let work = DeferredWork(submit: queue.submit)
    var retried = false
    work.schedule(after: .milliseconds(210)) { [weak work] in
        #expect(work?.isPending == false)
        work?.schedule(after: .milliseconds(1500)) { retried = true }
    }
    queue.actions[0]()
    #expect(work.isPending)
    queue.actions[1]()
    #expect(retried)
    #expect(!work.isPending)
}
