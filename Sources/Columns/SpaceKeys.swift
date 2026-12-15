import Carbon.HIToolbox
import Foundation

public struct KeyChord: Hashable, Sendable {
    public let code: Int
    public let modifiers: UInt32
    public init(_ code: Int, _ modifiers: UInt32) {
        self.code = code
        self.modifiers = modifiers & UInt32(cmdKey | shiftKey | optionKey | controlKey | kEventKeyModifierFnMask)
    }
    public init?(symbolic entry: Any?) {
        guard let entry = entry as? [String: Any], entry["enabled"] as? Bool == true,
            let value = entry["value"] as? [String: Any], let p = value["parameters"] as? [NSNumber],
            p.count == 3, (0..<128).contains(p[1].intValue)
        else { return nil }
        let flags = p[2].uint32Value
        var mods: UInt32 = 0
        for (bit, mask) in [(17, shiftKey), (18, controlKey), (19, optionKey), (20, cmdKey)] {
            if flags & (1 << bit) != 0 { mods |= UInt32(mask) }
        }
        if flags & (1 << 23) != 0 { mods |= UInt32(kEventKeyModifierFnMask) }
        self.init(p[1].intValue, mods)
    }

    public var labels: [String] {
        let mods = [(kEventKeyModifierFnMask, "fn"), (controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        let characters = Array("ASDFHGZXCV§BQWERYT123465=97-80]OU[IP↩LJ'K;\\,/NM.⇥ ⌫")
        let special = [
            48: "Tab", 49: "Espacio", 115: "Inicio", 119: "Fin", 123: "←", 124: "→", 125: "↓", 126: "↑", 50: "`",
        ]
        let name = special[code] ?? (characters.indices.contains(code) ? String(characters[code]) : "VK \(code)")
        return mods.compactMap { modifiers & UInt32($0.0) != 0 ? $0.1 : nil } + [name]
    }
}

public enum SpaceTarget: Int, CaseIterable, Sendable {
    case previous = 0
    case next, one, two, three, four, five, six, seven, eight, nine, ten
    public var symbolicID: String {
        switch self {
        case .previous: "79"
        case .next: "81"
        default: String(118 + rawValue - 2)
        }
    }
    public var name: String {
        switch self {
        case .previous: "Escritorio anterior"
        case .next: "Escritorio siguiente"
        default: "Escritorio \(rawValue - 1)"
        }
    }
    public var proposed: KeyChord {
        switch self {
        case .previous, .next:
            KeyChord(self == .previous ? kVK_ANSI_H : kVK_ANSI_L, UInt32(controlKey | optionKey | shiftKey))
        default:
            KeyChord(
                [18, 19, 20, 21, 23, 22, 26, 28, 25, 29][rawValue - 2], UInt32(cmdKey | optionKey | shiftKey))
        }
    }
    public func destination(in ids: [UInt64], current: UInt64) -> UInt64? {
        guard let index = ids.firstIndex(of: current) else { return nil }
        let target = self == .previous ? index - 1 : self == .next ? index + 1 : rawValue - 2
        return ids.indices.contains(target) && target != index ? ids[target] : nil
    }
}
