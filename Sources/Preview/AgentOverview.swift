import AppKit
import Columns

extension AgentCLI {
    struct Entry: Encodable {
        struct Point: Encodable { let x, y: CGFloat }
        let spaceNumber: Int
        let id: UInt32
        let app, bundle: String
        let focused: Bool
        let column, tab, row: Int?
        let selected: Bool?
        let visibility: WindowExposure
        let frame: LayoutState.Report.Frame
        let visiblePoint: Point?

        func matches(_ query: String, exact: Bool) -> Bool {
            [app, bundle].contains { name in
                exact ? name.caseInsensitiveCompare(query) == .orderedSame : name.localizedCaseInsensitiveContains(query)
            }
        }
    }

    struct Overview: Encodable {
        let spaceNumber: Int
        let current: Bool
        let mode: LayoutMode
        let source: String
        let animating, busy: Bool?
        let focused, lastFocused: UInt32?
        let columns: [Strip.ColumnInfo]
        let windows: [Entry]
    }

    struct Index {
        let currentSpace: Int
        let reports: [Overview]
        let records: [UInt32: SavedWindow]
        let state: LayoutState
    }

    static func index(_ requested: SpaceInfo?, ignoringPanel: UInt32? = nil, filter: ContextFilter? = nil) throws -> Index {
        guard AXIsProcessTrusted() else { throw AgentError("accessibility_required", "Falta Accesibilidad.") }
        let spaces = SpaceInfo.list()
        guard let active = Desktop.current(), let current = spaces.first(where: { $0.current && $0.id == active.id }),
              requested.map(spaces.contains) ?? true else { throw AgentError.changed }
        let state = try LayoutPort.current()
        guard state.space == active.id else { throw AgentError.changed }
        let config = try Configuration.load()
        let saved = try journal()
        let focus = Window.focusedID()
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]] else { throw AgentError.changed }
        let stack: [(UInt32, CGRect)] = rows.compactMap { row in
            guard let id = row["kCGWindowNumber"] as? UInt32, id != state.outlineID, id != ignoringPanel,
                  let bounds = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (id, frame)
        }
        var reports = [Overview]()
        var records = [UInt32: SavedWindow]()
        var cache = [pid_t: [UInt32: AXUIElement]]()
        for space in spaces where requested == nil || requested == space {
            let desktop = Desktop(id: space.id, area: active.area)
            let mode = config.modes[space.key] ?? .floating
            let inventory = try Window.inventory(desktop)
            let snapshot = mode == .tiling ? saved.snapshots?[space.id] : nil
            let strip = space.current ? state.strip : snapshot?.survivingLayout(inventory.map { $0.1 })
            let columns = strip?.columnInfo ?? []
            var windows = [Entry]()
            for (app, record) in inventory {
                let id = record.id
                // Filter before AX lookups, keeping all inventory and blockers for layout accuracy.
                if let filter, !filter.matches(id: id, app: app.localizedName ?? "",
                                               bundle: app.bundleIdentifier ?? "") { continue }
                let z = stack.firstIndex { $0.0 == id }
                if space.current && z == nil { continue }
                let column = columns.firstIndex { $0.ids.contains(id) }
                let group = column.map { columns[$0] }
                if group == nil {
                    // WindowServer also returns application helpers and transient panels.
                    if cache[record.pid] == nil { cache[record.pid] = Window.elements(record.pid) }
                    guard let ax = cache[record.pid]?[id],
                          attribute(ax, kAXRoleAttribute) as? String == kAXWindowRole,
                          attribute(ax, kAXMinimizedAttribute) as? Bool != true else { continue }
                }
                let position = group?.ids.firstIndex(of: id).map { $0 + 1 }
                let tabbed = group?.tabbed == true
                let hidden = tabbed && group?.selected != id
                let f = record.frame
                let blockers = z.map { stack.prefix($0).map { $0.1 } } ?? []
                let (visibility, point) = WindowExposure.measure(frame: f, area: desktop.area,
                    active: space.current, hidden: hidden, blockers: blockers)
                let ready = ignoringPanel == nil && state.animating == false && state.busy == false && z.map { stack[$0].1 == f } == true
                windows.append(Entry(spaceNumber: space.number, id: id, app: app.localizedName ?? "",
                    bundle: app.bundleIdentifier ?? "", focused: space.current && focus == id,
                    column: column.map { $0 + 1 }, tab: tabbed ? position : nil, row: tabbed ? nil : position,
                    selected: group.map { $0.selected == id }, visibility: visibility,
                    frame: .init(x: f.minX, y: f.minY, width: f.width, height: f.height),
                    visiblePoint: ready ? point.map { .init(x: $0.x, y: $0.y) } : nil))
                records[id] = record
            }
            let order = strip?.order ?? []
            let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) })
            windows.sort { (rank[$0.id] ?? Int.max) < (rank[$1.id] ?? Int.max) }
            let last = snapshot?.lastFocused.flatMap { strip?.order.contains($0) == true ? $0 : nil }
            reports.append(Overview(spaceNumber: space.number, current: space.current, mode: mode,
                source: space.current ? "live" : snapshot == nil ? "configuration" : "snapshot",
                animating: space.current ? state.animating : nil, busy: space.current ? state.busy : nil,
                focused: space.current ? focus : nil, lastFocused: space.current ? nil : last,
                columns: columns, windows: windows))
        }
        guard spaces == SpaceInfo.list() else { throw AgentError.changed }
        return Index(currentSpace: current.number, reports: reports, records: records, state: state)
    }
}
