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

    // The requested scope survives even when every navigation chord is occupied.
    private(set) var navigationEnabled = false
    private var scratchpadNavigation = false
    private(set) var needsNavigationRetry = false

    // Keep only directional navigation while a known tiled Space settles.
    // Force a full registration pass when the final scope becomes known.
    private var transitioning = false
    func beginTransition(reserved: Set<KeyChord>, resolve: (Shortcut) -> Shortcut) {
        transitioning = true
        let arrows = Shortcut.navigation.filter { $0.command == .left || $0.command == .right }
        for binding in Shortcut.navigation where !arrows.contains(where: { $0.command == binding.command }) {
            unregister(binding.command)
        }
        _ = register(arrows.filter { !contains($0.command) }.map(resolve), reserved: reserved)
    }

    func updateNavigation(_ enabled: Bool, scratchpad: Bool = false, refresh: Bool = false, reserved: @autoclosure () -> Set<KeyChord>,
                          resolve: (Shortcut) -> Shortcut) -> Set<Command>? {
        guard transitioning || enabled != navigationEnabled || (enabled && (refresh || scratchpadNavigation != scratchpad)) else { return nil }
        transitioning = false
        scratchpadNavigation = scratchpad
        navigationEnabled = enabled
        guard enabled else {
            needsNavigationRetry = false
            for binding in Shortcut.navigation { unregister(binding.command) }
            return []
        }
        let bindings = Shortcut.navigation.filter { !scratchpad || ScratchpadNavigation.commands.contains($0.command) }
        if scratchpad {
            for binding in Shortcut.navigation where !ScratchpadNavigation.commands.contains(binding.command) {
                unregister(binding.command)
            }
        }
        let missing = bindings.filter { !contains($0.command) }.map(resolve)
        let blocked = reserved()
        let failed = register(missing, reserved: blocked)
        // System reservations only change when the keyboard configuration changes.
        needsNavigationRetry = missing.contains { failed.contains($0.command) && !blocked.contains($0.chord) }
        return failed
    }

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
