import Columns
import Foundation

@MainActor
final class ScanCoordinator {
    enum Resume { case syncNavigation, reconcile }
    static let retryLimit = 3

    private var scan = SpaceScan()
    private var retries = 0
    private let followUp: DeferredWork
    private let currentID: @MainActor () -> UInt64?

    init(followUp: DeferredWork = DeferredWork(), currentID: @escaping @MainActor () -> UInt64? = Desktop.currentID) {
        self.followUp = followUp
        self.currentID = currentID
    }

    var isPending: Bool { followUp.isPending }

    func resetObservation() {
        followUp.cancel()
        scan.resetObservation()
    }

    func spaceChanged() {
        resetObservation()
        retries = 0
    }

    func shouldWait(space: UInt64, layout: Strip?, journal: Journal, live: [SavedWindow], floating: [UInt32],
                    sameDesktop: Bool, command: Command?,
                    now: @autoclosure () -> TimeInterval = ProcessInfo.processInfo.systemUptime,
                    existing: () -> Set<UInt32>? = { Window.visibleIDs(includingOffscreen: true) },
                    resume: @escaping (Resume) -> Void) -> Bool {
        let reference = layout.map {
            LayoutSnapshot($0, members: journal.entries.filter { $0.space == space })
        } ?? journal.snapshots?[space]
        let excluded = Set((journal.exceptions ?? []).filter { $0.space == space }.map(\.id)).union(floating)
        followUp.cancel()
        let waiting = scan.shouldWait(space: space, reference: reference, live: live, excluding: excluded,
                                      now: now(), sameDesktop: sameDesktop, existing: existing)
        // A late AX window may appear without sending a creation event.
        if waiting || scan.needsFollowUp {
            followUp.schedule(after: .milliseconds(waiting ? 210 : 1500)) { [currentID] in
                guard currentID() == space else { return }
                resume(waiting && command != nil ? .syncNavigation : .reconcile)
            }
        }
        return waiting
    }

    // AX retries share the layout queue so a newer layout request supersedes them.
    func retryIfPending(_ pending: Bool, command: Command?, attempt: Int, on layoutWork: DeferredWork,
                        retry: @escaping (Int) -> Void) {
        if command != nil || !pending { retries = attempt }
        guard pending, retries < Self.retryLimit else { return }
        retries += 1
        layoutWork.schedule(after: .milliseconds(400)) { [retries] in retry(retries) }
    }

    func reinsert(in strip: inout Strip, space: UInt64, live: [SavedWindow], now: TimeInterval) {
        scan.reinsert(in: &strip, space: space, live: live, now: now)
    }
}
