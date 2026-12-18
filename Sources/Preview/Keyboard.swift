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
