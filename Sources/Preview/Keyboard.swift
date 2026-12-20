import AppKit
import Carbon.HIToolbox
import Columns
import SpaceBridge

struct NativeKeys: Equatable {
    var reserved = Set<KeyChord>()
    var spaces = [SpaceTarget: KeyChord]()
    var verified = false

    static func read() -> Self {
        var result = Self()
        var array: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&array) == noErr,
            let rows = array?.takeRetainedValue() as? [[String: Any]],
            let prefs = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(
                forKey: "AppleSymbolicHotKeys")
        else { return result }
        for row in rows where row["kHISymbolicHotKeyEnabled"] as? Bool == true {
            if let code = row["kHISymbolicHotKeyCode"] as? Int,
                let mods = row["kHISymbolicHotKeyModifiers"] as? UInt32
            {
                result.reserved.insert(KeyChord(code, mods))
            }
        }
        for entry in prefs.values {
            if let chord = KeyChord(symbolic: entry) { result.reserved.insert(chord) }
        }
        for target in SpaceTarget.allCases {
            result.spaces[target] = KeyChord(symbolic: prefs[target.symbolicID])
        }
        result.verified = true
        return result
    }
}

@MainActor final class KeyboardModel: ObservableObject {
    @Published private(set) var overrides = UserDefaults.standard.dictionary(forKey: "shortcutOverrides") as? [String:String] ?? [:]
    var replace: ((Shortcut) throws -> Void)?
    @Published var system = NativeKeys.read()
    @Published var busy = Set<SpaceTarget>()
    @Published var conflicts = Set<Command>()
    @Published var message = ""
    @Published var enabled: Set<SpaceTarget>
    let supported: Bool = {
        if #available(macOS 27, *) { return MissionTransfer.available }
        return NCMoveSupported()
    }()
    var refresh: (() -> Void)?
    var send: ((SpaceTarget) -> Void)?
    init() {
        let values = UserDefaults.standard.array(forKey: "sendKeys") as? [Int] ?? [0, 1]
        enabled = Set(values.compactMap(SpaceTarget.init(rawValue:)))
    }
    func toggle(_ target: SpaceTarget, _ on: Bool) {
        if on { enabled.insert(target) } else { enabled.remove(target) }
        UserDefaults.standard.set(enabled.map(\.rawValue), forKey: "sendKeys")
        refresh?()
    }
}

extension KeyboardModel {
    func label(_ command: Command) -> String {
        bindings.first { $0.command == command }?.chord.labels.joined(separator: " ") ?? ""
    }

    func resolved(_ base: Shortcut) -> Shortcut {
        guard let value = overrides[base.name], let key = try? Shortcut(command: base.command, binding: value)
        else { return base }
        return key
    }

    var bindings: [Shortcut] { Shortcut.all.map { resolved($0) } }
    struct Row: Encodable {
        let command, title, binding, original: String
        let conflict: Bool
    }
    var report: [Row] {
        Shortcut.all.map { base in
            Row(command: base.name, title: base.title, binding: resolved(base).binding,
                original: base.binding, conflict: conflicts.contains(base.command))
        }
    }

    func change(_ name: String, _ value: String?) throws {
        guard let base = Shortcut.all.first(where: { $0.name == name }) else { throw AgentError.usage }
        let key = try value.map { try Shortcut(command: base.command, binding: $0) } ?? base
        guard let replace else { throw AgentError("shortcuts_unavailable", "Abre NativeColumns.") }
        refresh?()
        try key.validate(against: bindings, system: system, transfers: enabled)
        if resolved(base).chord != key.chord || conflicts.contains(key.command) { try replace(key) }
        overrides[name] = key.chord == base.chord ? nil : key.binding
        UserDefaults.standard.set(overrides, forKey: "shortcutOverrides")
        refresh?()
    }
}
