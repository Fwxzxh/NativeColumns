import AppKit
import Carbon.HIToolbox
import Columns

extension NativeKeys {
    func menuDestination(code: Int, flags: CGEventFlags) -> Int? {
        guard verified else { return nil }
        var modifiers: UInt32 = 0
        for (flag, mask) in [(CGEventFlags.maskCommand, cmdKey), (.maskControl, controlKey),
                             (.maskAlternate, optionKey), (.maskShift, shiftKey),
                             (.maskSecondaryFn, kEventKeyModifierFnMask)] where flags.contains(flag) {
            modifiers |= UInt32(mask)
        }
        guard modifiers != 0 else { return nil }
        let chord = KeyChord(code, modifiers)
        let matches = spaces.filter { $0.value == chord }
        guard matches.count == 1, let target = matches.first?.key, target.rawValue >= SpaceTarget.one.rawValue
        else { return nil }
        return target.rawValue - 1
    }
}

// Interpolate all parts of the slide with the same weight. The curve
// flattens at one second so a pause never adds a final step in duration.
struct MenuPace: Equatable {
    let weight: Double

    init(interval: CFTimeInterval) {
        let t = min(1, max(0, (interval - 0.30) / 0.70))
        weight = t * t * (3 - 2 * t) + 0.25 * t * (1 - t) * (1 - t)
    }

    static let full = MenuPace(interval: 1)
    static let short = MenuPace(interval: 0)

    func interpolate(from short: Double, to full: Double) -> Double {
        if weight == 1 { return full }
        return short + weight * (full - short)
    }

    func duration(full: Double) -> Double {
        interpolate(from: min(0.14, full), to: full)
    }
}

// Event taps can run late while the main thread reconciles a Space.
// Never give a delayed keystroke a fresh prediction window.
struct MenuShortcutCadence {
    private var lastPress: CFTimeInterval?
    private var pace = MenuPace.full
    private var directUntil: CFTimeInterval = 0

    mutating func prediction(pressed: CFTimeInterval, now: CFTimeInterval) -> CFTimeInterval? {
        let interval = lastPress.map { pressed - $0 } ?? 1
        lastPress = pressed
        let deadline = pressed + 0.25
        pace = now < deadline ? MenuPace(interval: interval) : .short
        // Prediction and presentation are independent. During a burst use
        // the confirmed Space, but keep the same continuous duration curve.
        guard pace == .full else {
            directUntil = now + 0.70
            return nil
        }
        directUntil = 0
        return deadline
    }

    func motion(at now: CFTimeInterval) -> MenuPace {
        guard let lastPress, now - lastPress < 0.70 || followsCurrentSpace(at: now) else { return .full }
        return pace
    }

    func followsCurrentSpace(at now: CFTimeInterval) -> Bool { now < directUntil }
}

// Only observe configured numbered shortcuts. Never consume an event, read
// text, retain key codes or ask for additional permissions.
@MainActor final class MenuShortcut {
    private var tap: CFMachPort?
    private weak var monitor: FocusMonitor?

    func start(_ monitor: FocusMonitor) {
        guard tap == nil, CGPreflightListenEventAccess() else { return }
        self.monitor = monitor
        let callback: CGEventTapCallBack = { _, type, event, pointer in
            guard let pointer else { return nil }
            MainActor.assumeIsolated {
                let listener = Unmanaged<MenuShortcut>.fromOpaque(pointer).takeUnretainedValue()
                if type == .tapDisabledByTimeout, let tap = listener.tap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                guard type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
                      let monitor = listener.monitor,
                      let n = monitor.preferences.keyboard.system.menuDestination(
                        code: Int(event.getIntegerValueField(.keyboardEventKeycode)), flags: event.flags)
                else { return }
                let pressed = Double(event.timestamp) / 1_000_000_000
                monitor.anticipateMenu(n, pressed: pressed)
            }
            return nil
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .listenOnly, eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
    }

    isolated deinit {
        if let tap { CFMachPortInvalidate(tap) }
    }
}
