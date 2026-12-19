import Columns
import Foundation

struct ContextFilter {
    let apps: [String]
    let id: UInt32?

    static func validApp(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !value.hasPrefix("--") && value.utf8.count <= 512 && !value.contains("\0")
    }

    func matches(id: UInt32, app: String, bundle: String) -> Bool {
        if let target = self.id { return target == id }
        return apps.isEmpty || apps.contains {
            app.localizedCaseInsensitiveContains($0) || bundle.localizedCaseInsensitiveContains($0)
        }
    }
}

// A compact routing response, never a source of click coordinates.
struct AgentContext: Encodable {
    struct Item: Encodable {
        let id: UInt32
        let app: String
        let spaceNumber: Int
        let column, row, tab: Int?
        let selected: Bool?
        let focused: Bool
        let visibility: WindowExposure
    }

    let currentSpace: Int
    let total: Int
    let windows: [Item]
    let truncated: Bool

    init(currentSpace: Int, items: [Item], limit: Int) {
        self.currentSpace = currentSpace
        total = items.count
        truncated = total > limit
        // Stable within each group so the layout order is preserved.
        func priority(_ item: Item) -> Int {
            if item.focused { return 0 }
            if item.spaceNumber != currentSpace { return 3 }
            return item.visibility == .full || item.visibility == .partial ? 1 : 2
        }
        windows = Array(items.sorted { priority($0) < priority($1) }.prefix(limit))
    }
}

extension AgentCLI {
    static func context(_ args: ArraySlice<String>) throws {
        let apps = args.prefix { !$0.hasPrefix("--") }
        let options = try AgentOptions(args.dropFirst(apps.count), allowed: ["--space", "--id", "--limit"])
        guard apps.count <= 16, apps.allSatisfy(ContextFilter.validApp),
              let limit = Int(options["--limit"] ?? "8"), (1...50).contains(limit) else { throw AgentError.usage }
        var id: UInt32?
        if let raw = options["--id"] {
            guard apps.isEmpty, let value = UInt32(raw), value > 0 else { throw AgentError.usage }
            id = value
        }
        let requested: SpaceInfo?
        if let space = options["--space"] { requested = try target(space) }
        else { requested = apps.isEmpty && id == nil ? try target(nil) : nil }
        let data = try index(requested, filter: ContextFilter(apps: Array(apps), id: id))
        let items = data.reports.flatMap(\.windows).map {
            AgentContext.Item(id: $0.id, app: $0.app, spaceNumber: $0.spaceNumber,
                              column: $0.column, row: $0.row, tab: $0.tab,
                              selected: $0.tab == nil ? nil : $0.selected,
                              focused: $0.focused, visibility: $0.visibility)
        }
        try emit(AgentContext(currentSpace: data.currentSpace, items: items, limit: limit))
    }
}
