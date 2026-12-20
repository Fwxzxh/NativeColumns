import Carbon.HIToolbox
import Columns

@MainActor
final class HotkeyRegistry {
    nonisolated static let signature: UInt32 = 0x4E434F4C
    nonisolated static let sendSignature: UInt32 = 0x4E435350
    typealias Release = () -> Bool
    typealias Reserve = (KeyChord, EventHotKeyID) -> Release?
    private let reserve: Reserve
    private var commands: [Command: Release] = [:]
    private var transfers: [SpaceTarget: Release] = [:]

    init(reserve: @escaping Reserve = { chord, id in
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(chord.code), chord.modifiers, id,
                                  GetApplicationEventTarget(), 0, &ref) == noErr, let ref else { return nil }
        return { UnregisterEventHotKey(ref) == noErr }
    }) {
        self.reserve = reserve
    }

    var count: Int { commands.count }
    func contains(_ command: Command) -> Bool { commands[command] != nil }
    func canSend(_ target: SpaceTarget) -> Bool { transfers[target] != nil }

    func register(_ bindings: [Shortcut], reserved: Set<KeyChord>) -> Set<Command> {
        var conflicts = Set<Command>()
        for binding in bindings where !contains(binding.command) {
            let id = EventHotKeyID(signature: Self.signature, id: binding.command.rawValue)
            guard !reserved.contains(binding.chord), let release = reserve(binding.chord, id) else {
                conflicts.insert(binding.command)
                continue
            }
            commands[binding.command] = release
        }
        return conflicts
    }

    func replace(_ binding: Shortcut) throws {
        let id = EventHotKeyID(signature: Self.signature, id: binding.command.rawValue)
        guard let release = reserve(binding.chord, id) else {
            throw AgentError("shortcut_conflict", "Otra aplicación usa esta combinación.")
        }
        guard let old = commands[binding.command] else { _ = release(); return }
        guard old() else {
            _ = release()
            throw AgentError("shortcut_busy", "No se pudo liberar el atajo anterior.")
        }
        commands[binding.command] = release
    }

    func unregister(_ command: Command) {
        _ = commands.removeValue(forKey: command)?()
    }

    private func reserveTransfer(_ target: SpaceTarget) -> Release? {
        reserve(target.proposed, EventHotKeyID(signature: Self.sendSignature, id: UInt32(target.rawValue)))
    }

    func checkSendKeys(reserved: Set<KeyChord>) -> Int {
        var count = 0
        for target in SpaceTarget.allCases where !reserved.contains(target.proposed) {
            if let release = reserveTransfer(target) {
                _ = release()
                count += 1
            }
        }
        return count
    }

    func updateSendKeys(enabled: Set<SpaceTarget>, reserved: Set<KeyChord>, bindings: [Shortcut] = Shortcut.all) -> Set<SpaceTarget> {
        let blocked = reserved.union(bindings.map(\.chord))
        var busy = Set<SpaceTarget>()
        for target in SpaceTarget.allCases {
            let collision = blocked.contains(target.proposed)
            if collision { busy.insert(target) }
            guard enabled.contains(target), !collision else {
                _ = transfers.removeValue(forKey: target)?()
                continue
            }
            guard !canSend(target) else { continue }
            if let release = reserveTransfer(target) { transfers[target] = release }
            else { busy.insert(target) }
        }
        return busy
    }
}
