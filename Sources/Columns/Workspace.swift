import Foundation

public enum LayoutMode: String, Codable, CaseIterable, Sendable {
    case tiling, floating
}

public struct Gaps: Codable, Equatable, Sendable {
    public var top = 12, bottom = 12, left = 12, right = 12, inner = 12
    public init() {}
    public var valid: Bool { [top,bottom,left,right,inner].allSatisfy { (0...80).contains($0) } }
    public var spacing: CGFloat { CGFloat(inner) }

    public func box(_ area: CGRect) -> CGRect {
        CGRect(x: area.minX + CGFloat(left), y: area.minY + CGFloat(top),
               width: area.width - CGFloat(left + right), height: area.height - CGFloat(top + bottom))
    }
    // The strip engine subtracts its inter-window gap on all four sides.
    public func container(_ area: CGRect) -> CGRect {
        box(area).insetBy(dx: -spacing, dy: -spacing)
    }

    public mutating func set(_ name: String, _ value: Int) -> Bool {
        guard (0...80).contains(value) else { return false }
        switch name {
        case "top": top = value
        case "bottom": bottom = value
        case "left": left = value
        case "right": right = value
        case "inner": inner = value
        default: return false
        }
        return true
    }
}

public struct WorkspaceConfig: Codable, Equatable, Sendable {
    public var modes: [String:LayoutMode] = [:]
    public var gaps = Gaps()
    // Older configurations omit this key.
    public var rules: [WindowRule]?
    public init() {}
}

public struct LayoutSnapshot: Codable {
    private let strip: Strip
    private let members: [SavedWindow]
    var windowIDs: Set<UInt32> { Set(members.map(\.id)) }
    public init(_ layout: Strip, members: [SavedWindow]) {
        strip = layout
        self.members = members.filter { layout.order.contains($0.id) }
    }

    // Keep absent neighbors as placement anchors without changing the live strip.
    func includingAnchors(_ ids: Set<UInt32>, from older: LayoutSnapshot) -> LayoutSnapshot {
        let missing = ids.subtracting(strip.order)
        let anchors = older.members.filter { missing.contains($0.id) }
        guard !anchors.isEmpty else { return self }
        let combined = members + anchors
        guard let source = older.survivingLayout(combined) else { return self }
        var layout = strip
        for id in source.order where missing.contains(id) {
            layout.insertMissing(id, from: source)
        }
        return LayoutSnapshot(layout, members: combined)
    }

    public var lastFocused: UInt32? { strip.current }

    // Display only. Saved members may be stale until the live scan completes.
    public func menuDiagram(viewport: CGRect, gap: CGFloat = 12) -> Diagram {
        guard let focus = strip.current else { return strip.diagram(viewport: viewport) }
        // Recreate the visible fractions on a copy, without moving any windows.
        var preview = strip
        // Missing minimums exclude windows from allFrames. Use their preferred widths.
        let minimums = Dictionary(uniqueKeysWithValues: preview.order.map { ($0, CGSize.zero) })
        let frames = preview.allFrames(in: viewport.insetBy(dx: -gap, dy: -gap),
                                       minimums: minimums, focus: focus, gap: gap)
        return preview.diagram(frames: frames, viewport: viewport)
    }

    public func contains(_ record: SavedWindow) -> Bool {
        members.contains { $0.matches(record) }
    }

    public func survivingLayout(_ live: [SavedWindow]) -> Strip? {
        let survivors = live.filter(contains).map(\.id)
        guard !survivors.isEmpty else { return nil }
        var result = strip
        // Drop stale identities before admitting newly opened windows, even for reused IDs.
        let focus = strip.current.flatMap { survivors.contains($0) ? $0 : nil } ?? survivors.first
        result.update(windows: survivors, focused: focus)
        return result
    }

    public func recall(_ live: [SavedWindow], initialWidths: [UInt32: Int] = [:]) -> Strip? {
        guard var result = survivingLayout(live) else { return nil }
        let focus = result.current
        result.update(windows: live.map(\.id), focused: focus, initialWidths: initialWidths)
        return result
    }
}

extension Journal {
    public mutating func capture(_ layout: Strip, in space: UInt64) {
        let members = entries.filter { $0.space == space }
        let snapshot = LayoutSnapshot(layout, members: members)
        if snapshots == nil { snapshots = [:] }
        snapshots?[space] = snapshot
    }
}
