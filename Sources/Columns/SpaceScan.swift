import Foundation

// WindowServer and Accessibility can report different subsets during a Space change.
// A complete scan is always usable immediately, even after a partial one.
public struct SpaceScan {
    private var space: UInt64?
    private var absent: Set<UInt32> = []
    private var since: TimeInterval = 0
    private struct Recovery {
        let space: UInt64
        let snapshot: LayoutSnapshot
        var ids: Set<UInt32>
        let expires: TimeInterval
    }
    private var recovery: [Recovery] = []

    public init() {}

    private var confirmed = false
    public private(set) var needsFollowUp = false

    public mutating func resetObservation() {
        space = nil
        absent = []
        confirmed = false
        needsFollowUp = false
    }

    public mutating func shouldWait(space id: UInt64, reference: LayoutSnapshot?,
                                    live: [SavedWindow], excluding: Set<UInt32>,
                                    now: TimeInterval, sameDesktop: Bool = false,
                                    existing: () -> Set<UInt32>? = { nil }) -> Bool {
        needsFollowUp = false
        recovery.removeAll { $0.expires <= now }
        guard let reference else { resetObservation(); return false }
        let visible = Set(live.map(\.id))
        let missing = reference.windowIDs.subtracting(visible).subtracting(excluding)
        guard !missing.isEmpty else { resetObservation(); return false }
        // Only bypass the grace period for a confirmed destruction on the same Space.
        // Hidden, minimized and temporarily inaccessible windows still exist in WindowServer.
        let known = existing()
        if sameDesktop, !visible.isEmpty, let all = known, visible.isSubset(of: all), missing.isDisjoint(with: all) {
            resetObservation()
            return false
        }
        if space != id || missing != absent {
            space = id
            absent = missing
            since = now
            confirmed = false
        }
        // WindowServer can retain a closing window through its exit animation.
        // On the settled desktop, allow reflow on the second scan while keeping recovery.
        guard now - since >= (sameDesktop ? 0.18 : 0.6) else { return true }
        guard !confirmed else { return false }
        confirmed = true
        needsFollowUp = true
        // Keep only the latest reference for each missing ID. Minimized and
        // hidden windows can stay in WindowServer much longer than a slow scan.
        for i in recovery.indices where recovery[i].space == id {
            recovery[i].ids.subtract(missing)
        }
        recovery.removeAll { $0.ids.isEmpty }
        // A later absence must remember earlier neighbors even if they return
        // first. Only the current missing IDs inherit this recovery's lifetime.
        var snapshot = reference
        for previous in recovery.reversed() where previous.space == id {
            snapshot = snapshot.includingAnchors(previous.ids.subtracting(excluding), from: previous.snapshot)
        }
        let retained = missing.intersection(known ?? [])
        let transient = missing.subtracting(retained)
        if !transient.isEmpty {
            recovery.append(Recovery(space: id, snapshot: snapshot, ids: transient, expires: now + 15))
        }
        if !retained.isEmpty {
            recovery.append(Recovery(space: id, snapshot: snapshot, ids: retained, expires: .infinity))
        }
        if recovery.count > 32 { recovery.removeFirst(recovery.count - 32) }
        return false
    }

    public mutating func reinsert(in strip: inout Strip, space: UInt64, live: [SavedWindow], now: TimeInterval) {
        // Restore newer neighbors first so earlier columns have anchors.
        for i in recovery.indices.reversed() {
            let previous = recovery[i]
            guard previous.space == space, previous.expires > now else { continue }
            guard let original = previous.snapshot.survivingLayout(live) else { continue }
            for id in original.order where previous.ids.contains(id) {
                strip.insertMissing(id, from: original)
                recovery[i].ids.remove(id)
            }
        }
        recovery.removeAll { $0.ids.isEmpty }
    }
}
