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
        let ids: Set<UInt32>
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
        if !visible.isEmpty, let all = existing(), visible.isSubset(of: all), missing.isDisjoint(with: all) {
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
        // Real closes must eventually reflow. Keep a short-lived copy for slow apps.
        // A second disappearance must not discard the first window's column.
        recovery.append(Recovery(space: id, snapshot: reference, ids: missing, expires: now + 15))
        if recovery.count > 32 { recovery.removeFirst() }
        return false
    }

    public func reinsert(in strip: inout Strip, space: UInt64, live: [SavedWindow], now: TimeInterval) {
        // Restore newer neighbors first so earlier columns have anchors.
        for previous in recovery.reversed() where previous.space == space && previous.expires > now {
            guard let original = previous.snapshot.survivingLayout(live) else { continue }
            for id in original.order where previous.ids.contains(id) {
                strip.insertMissing(id, from: original)
            }
        }
    }
}
