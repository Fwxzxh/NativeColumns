import Columns
import Foundation

struct LayoutPlanner {
    struct Plan {
        let strip: Strip
        let focus: UInt32
        let frames: [UInt32: CGRect]
        let travel: CGFloat
        let opening: UInt32?
        let recalledFocus: UInt32?
    }

    let space: UInt64
    let area: CGRect
    let gaps: Gaps
    let layout: Strip?
    let journal: Journal

    func plan(command: Command?, from front: UInt32, expected: UInt32?, newArrival: Bool,
              cachedFrames: [UInt32: CGRect]?, live: @autoclosure () -> [SavedWindow],
              initialWidths: @autoclosure () -> [UInt32: Int], minimums: @autoclosure () -> [UInt32: CGSize],
              reinsert: (inout Strip, [SavedWindow]) -> Void) -> Plan? {
        // Cached arrows need neither the full records nor sizing rules unless translation fails.
        lazy var records = live()
        lazy var sizes = minimums()
        let widths = cachedFrames == nil ? initialWidths() : [:]
        var recalled: Strip?
        if layout == nil {
            if let snapshot = journal.snapshots?[space] {
                recalled = snapshot.recall(records, initialWidths: widths)
            } else if !journal.entries.isEmpty {
                recalled = journal.resume(records, in: area, minimums: sizes)
            }
        }
        var strip = layout ?? recalled ?? Strip()
        var focus = recalled?.current ?? front
        var opening: UInt32?
        if cachedFrames == nil {
            let ordered = layout == nil ? records.sorted { $0.frame.minX < $1.frame.minX } : records
            reinsert(&strip, records)
            if newArrival, let arrival = records.first(where: { $0.id == focus }),
               journal.original(for: arrival) == nil, !strip.order.contains(focus) {
                opening = focus
                strip.insertOpening(focus, initialWidth: widths[focus])
            }
            strip.update(windows: ordered.map(\.id), focused: focus, initialWidths: widths)
        }

        let container = gaps.container(area)
        if let command, command != .tile {
            guard let next = strip.navigate(command, from: front, area: container,
                                            minimums: cachedFrames == nil ? sizes : [:], gap: gaps.spacing),
                  expected == nil || next == expected else { return nil }
            focus = next
        }
        let oldOffset = strip.offset
        let frames: [UInt32: CGRect]
        if let cachedFrames, let shifted = strip.translating(cachedFrames, focus: focus, in: container, gap: gaps.spacing) {
            frames = shifted
        } else {
            frames = strip.allFrames(in: container, minimums: sizes, focus: focus, gap: gaps.spacing)
        }
        return Plan(strip: strip, focus: focus, frames: frames, travel: oldOffset - strip.offset,
                    opening: opening, recalledFocus: recalled?.current)
    }
}
