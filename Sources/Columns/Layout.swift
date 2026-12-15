import CoreGraphics
import Foundation

extension Strip {
    // Equal-width preview used for legacy two-column recovery.
    public func frames(in area: CGRect, gap: CGFloat = 12) -> [UInt32: CGRect] {
        guard !order.isEmpty, gap >= 0, area.width > 3 * gap, area.height > 2 * gap else { return [:] }
        let width = order.count == 1 ? area.width - 2 * gap : floor((area.width - 3 * gap) / 2)
        return Dictionary(uniqueKeysWithValues: order.enumerated().map { index, id in
            (id, CGRect(x: area.minX + gap + CGFloat(index - first) * (width + gap),
                        y: area.minY + gap, width: width, height: area.height - 2 * gap))
        })
    }
}

extension Strip {
    public func placements(in area: CGRect, gap: CGFloat = 12) -> [UInt32: CGRect] {
        let all = frames(in: area, gap: gap)
        return all.filter { visible.contains($0.key) && area.contains($0.value) }
    }
}

public struct SavedWindow: Codable, Equatable, Sendable {
    public let space: UInt64
    public let id: UInt32
    public let pid: Int32
    public let launch: Date
    public let frame: CGRect

    public init(space: UInt64, id: UInt32, pid: Int32, launch: Date, frame: CGRect) {
        self.space = space
        self.id = id
        self.pid = pid
        self.launch = launch
        self.frame = frame
    }

    public func matches(_ other: SavedWindow) -> Bool {
        space == other.space && id == other.id && pid == other.pid && launch == other.launch
    }
}

public struct Journal: Codable {
    public var snapshots: [UInt64: LayoutSnapshot]?
    var floatingLayouts: [UInt64: LayoutSnapshot]?
    public var exceptions: [SavedWindow]?
    public private(set) var entries: [SavedWindow] = []
    public init() {}
    public mutating func remember(_ item: SavedWindow) {
        guard !entries.contains(where: { $0.matches(item) }) else { return }
        entries.removeAll { $0.id == item.id }
        entries.append(item)
    }
    public func original(for item: SavedWindow) -> CGRect? {
        entries.first { $0.matches(item) }?.frame
    }
    public mutating func forget(_ item: SavedWindow) {
        entries.removeAll { $0.matches(item) }
    }
}

public enum OutlineGeometry {
    public static func bounds(_ frame: CGRect, screen: CGRect, width: CGFloat) -> CGRect? {
        guard (1...5).contains(width), frame.width > 0, frame.height > 0 else { return nil }
        let converted = CGRect(x: frame.minX, y: screen.maxY - frame.maxY,
                               width: frame.width, height: frame.height)
        guard converted.intersects(screen) else { return nil }
        let margin = screen.contains(converted.insetBy(dx: -width, dy: -width)) ? width : 0
        return converted.insetBy(dx: -margin, dy: -margin)
    }
}

extension Journal {
    // Resume only after matching live window identities and the previous geometry.
    public func resume(_ windows: [SavedWindow], in area: CGRect, minimums: [UInt32: CGSize] = [:]) -> Strip? {
        let saved = windows.filter { original(for: $0) != nil }
        // In 0.9, invisible columns could still occupy the same physical slot.
        // A full-width neighbor clipped by the screen identifies the scroll offset.
        let box = area.insetBy(dx: 12, dy: 12)
        // Recognise the settled full-width view with neighbors on either edge.
        if saved.count >= 2, saved.count == windows.count, let wide = saved.first(where: { $0.frame == box }) {
            let ordered = saved.sorted { $0.frame.minX < $1.frame.minX }
            var result = Strip()
            result.update(windows: ordered.map(\.id), focused: wide.id)
            _ = result.navigate(.fullWidth, from: wide.id)
            let frames = result.allFrames(in: area, minimums: minimums, focus: wide.id)
            let matches = ordered.allSatisfy { window in
                guard window.space == wide.space, let target = frames[window.id] else { return false }
                let path = ColumnPath(current: window.frame, target: target, area: area, travel: 0, interruptedX: nil)
                return path.frame(1) == window.frame
            }
            if matches { return result }
        }
        for wide in saved where wide.frame.size == box.size && wide.frame.minY == box.minY
            && wide.frame.minX != box.minX && wide.frame.intersects(box) {
            let before = wide.frame.minX < box.minX
            for adjacent in saved where adjacent.space == wide.space && adjacent.id != wide.id {
                let pair = before ? [wide.id, adjacent.id] : [adjacent.id, wide.id]
                var result = Strip()
                result.update(windows: pair + windows.map(\.id), focused: nil)
                _ = result.navigate(.fullWidth, from: wide.id)
                let frames = result.scroll(in: area, minimums: minimums, focus: adjacent.id)
                if frames[wide.id] == wide.frame && frames[adjacent.id] == adjacent.frame { return result }
            }
        }
        for left in saved where left.frame.minX == area.minX + 12 {
            for right in saved where right.space == left.space && right.frame.minX == left.frame.maxX + 12 && left.id != right.id {
                var result = Strip()
                result.update(windows: [left.id, right.id] + windows.map(\.id), focused: nil)
                let frames = minimums.isEmpty ? result.placements(in: area)
                    : result.constrained(in: area, minimums: minimums, focus: left.id)
                if frames[left.id] == left.frame && frames[right.id] == right.frame { return result }
            }
        }
        return nil
    }
}
