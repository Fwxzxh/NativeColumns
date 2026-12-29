import Foundation

/// Geometry is frozen at mouse-down. Every sample is relative to the same boundary.
public struct TileDivider: Equatable {
    public let vertical: Bool
    public let rect: CGRect
    public let before, after: [UInt32]
    private let limits: ClosedRange<CGFloat>
    private let frames: [UInt32: CGRect]

    public func coordinate(_ p: CGPoint) -> CGFloat { vertical ? p.x : p.y }

    public func delta(_ raw: CGFloat) -> CGFloat {
        min(limits.upperBound, max(limits.lowerBound, raw.rounded()))
    }

    /// Only a change to the shared edge counts. Ignore moves and perpendicular resizes.
    public func displacement(of id: UInt32, to frame: CGRect) -> CGFloat? {
        guard let start = frames[id], before.contains(id) || after.contains(id) else { return nil }
        let first = before.contains(id)
        let fixed = vertical ? (first ? start.minX - frame.minX : start.maxX - frame.maxX)
                             : (first ? start.minY - frame.minY : start.maxY - frame.maxY)
        guard abs(fixed) <= 1 else { return nil }
        return (first ? 1 : -1) * (vertical ? frame.width - start.width : frame.height - start.height)
    }

    /// The largest frame covers every position because the outer edge is fixed.
    public func maximumFrame(for id: UInt32) -> CGRect? {
        targets(before.contains(id) ? limits.upperBound : limits.lowerBound)[id]
    }

    public func targets(_ raw: CGFloat) -> [UInt32: CGRect] {
        let d = delta(raw)
        var result: [UInt32: CGRect] = [:]
        for id in before + after {
            guard var frame = frames[id] else { continue }
            let first = before.contains(id)
            if vertical {
                if !first { frame.origin.x += d }
                frame.size.width += first ? d : -d
            } else {
                if !first { frame.origin.y += d }
                frame.size.height += first ? d : -d
            }
            result[id] = frame
        }
        return result
    }

    fileprivate init?(vertical: Bool, before: [UInt32], after: [UInt32], box: CGRect,
                      frames: [UInt32: CGRect], minimums: [UInt32: CGSize]) {
        guard let a = before.first.flatMap({ frames[$0] }), let b = after.first.flatMap({ frames[$0] }),
              (before + after).allSatisfy({ id in
                  guard let f = frames[id] else { return false }
                  return box.contains(f) && minimums[id] != nil
              }) else { return nil }
        func slack(_ ids: [UInt32]) -> CGFloat {
            ids.compactMap { id -> CGFloat? in
                guard let f = frames[id], let m = minimums[id] else { return nil }
                return vertical ? f.width - max(1, m.width) : f.height - max(1, m.height)
            }.min() ?? 0
        }
        let left = slack(before), right = slack(after)
        guard left >= 0, right >= 0, left + right > 0 else { return nil }
        self.limits = -left...right
        self.vertical = vertical
        self.before = before
        self.after = after
        self.frames = frames
        if vertical {
            guard b.minX >= a.maxX else { return nil }
            rect = CGRect(x: a.maxX, y: box.minY, width: b.minX - a.maxX, height: box.height)
        } else {
            guard b.minY >= a.maxY else { return nil }
            rect = CGRect(x: a.minX, y: a.maxY, width: a.width, height: b.minY - a.maxY)
        }
    }

    fileprivate func height(_ id: UInt32) -> CGFloat? { frames[id]?.height }
}

extension Strip {
    public func dividers(in box: CGRect, frames: [UInt32: CGRect], minimums: [UInt32: CGSize]) -> [TileDivider] {
        var result: [TileDivider] = []
        for (a,b) in zip(columns, columns.dropFirst()) {
            if let divider = TileDivider(vertical: true, before: a.ids, after: b.ids,
                                         box: box, frames: frames, minimums: minimums) { result.append(divider) }
        }
        for column in columns where !column.showsTabs {
            for (a,b) in zip(column.ids, column.ids.dropFirst()) {
                if let divider = TileDivider(vertical: false, before: [a], after: [b],
                                             box: box, frames: frames, minimums: minimums) { result.append(divider) }
            }
        }
        return result
    }

    public mutating func resize(_ divider: TileDivider, by delta: CGFloat, box: CGRect, gap: CGFloat) {
        let targets = divider.targets(delta)
        if divider.vertical {
            guard box.width > gap else { return }
            for i in columns.indices {
                guard let id = columns[i].ids.first, let frame = targets[id] else { continue }
                columns[i].width = frame.width / (box.width - gap)
                columns[i].full = false
            }
        } else if let id = divider.before.first, let column = columns.first(where: { $0.ids.contains(id) }) {
            // Use measured heights even for untouched rows pinned at their minimum.
            let total = box.height - gap * CGFloat(column.ids.count - 1)
            guard total > 0 else { return }
            for row in column.ids {
                if let h = targets[row]?.height ?? divider.height(row) { heights[row] = h / total }
            }
        }
    }
}
