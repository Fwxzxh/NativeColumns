import AppKit
import Columns

struct SpaceInfo: Codable, Identifiable, Equatable {
    let id: UInt64
    let key: String
    let number: Int
    let current: Bool

    @MainActor static func list() -> [Self] {
        guard let displays = readDisplays(cid)?.takeRetainedValue() as? [[String:Any]],
              displays.count == 1, let display = displays.first,
              let spaces = display["Spaces"] as? [[String:Any]] else { return [] }
        let active = (display["Current Space"] as? [String:Any])?["ManagedSpaceID"] as? UInt64
        var result: [Self] = []
        for sp in spaces where sp["type"] as? Int == 0 {
            guard let id = sp["ManagedSpaceID"] as? UInt64 else { continue }
            let uuid = sp["uuid"] as? String ?? ""
            result.append(Self(id: id,key: uuid.isEmpty ? "native-\(id)" : uuid,
                               number: result.count + 1,current: id == active))
        }
        return result
    }
}

enum Configuration {
    static let directory = URL.applicationSupportDirectory.appendingPathComponent("NativeColumns")
    static let file = directory.appendingPathComponent("configuration.json")
    static let changed = Notification.Name("local.nativecolumns.configurationChanged")
    static let usage = "Uso: --config show | mode current|N tiling|floating | gaps top=8 bottom=12 left=12 right=12 inner=12"
    private static func validRules(_ config: WorkspaceConfig) -> Bool {
        let rules = config.rules ?? []
        return rules.allSatisfy(\.valid) && Set(rules.map(\.id)).count == rules.count
    }

    static func load() throws -> WorkspaceConfig {
        guard FileManager.default.fileExists(atPath: file.path) else { return WorkspaceConfig() }
        let value = try JSONDecoder().decode(WorkspaceConfig.self, from: Data(contentsOf: file))
        guard value.gaps.valid, validRules(value) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }
    static func edit(_ change: (inout WorkspaceConfig) throws -> Void) throws -> WorkspaceConfig {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = open(directory.appendingPathComponent("config.lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        var config = try load()
        try change(&config)
        guard config.gaps.valid, validRules(config) else { throw CocoaError(.fileWriteUnknown) }
        try JSONEncoder().encode(config).write(to: file, options: .atomic)
        return config
    }

    @MainActor static func cli(_ args: [String]) -> Never {
        do {
            let spaces = SpaceInfo.list()
            let config: WorkspaceConfig
            if args == ["show"] { config = try load() }
            else {
                config = try edit { config in
                    if args.first == "mode", args.count == 3,
                       let space = spaces.first(where: { args[1] == "current" ? $0.current : String($0.number) == args[1] }),
                       let mode = LayoutMode(rawValue: args[2]) {
                        config.modes[space.key] = mode
                    } else if args.first == "gaps", args.count > 1 {
                        for arg in args.dropFirst() {
                            let pair = arg.components(separatedBy: "=")
                            guard pair.count == 2, let value = Int(pair[1]), config.gaps.set(pair[0],value)
                            else { throw CocoaError(.fileReadInvalidFileName) }
                        }
                    } else { throw CocoaError(.fileReadInvalidFileName) }
                }
                DistributedNotificationCenter.default().postNotificationName(changed, object: nil,
                    userInfo: nil, deliverImmediately: true)
            }
            struct Row: Encodable { let number: Int; let current: Bool; let mode: String }
            struct Output: Encodable { let gaps: Gaps; let spaces: [Row] }
            let output = Output(gaps: config.gaps, spaces: spaces.map {
                Row(number: $0.number, current: $0.current, mode: config.modes[$0.key]?.rawValue ?? "floating")
            })
            print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("\(usage)\n\(error.localizedDescription)\n".utf8))
            exit(2)
        }
    }
}
