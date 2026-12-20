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
                let deadline = CACurrentMediaTime() + 0.25
                DispatchQueue.main.async { [weak monitor] in monitor?.anticipateMenu(n, deadline: deadline) }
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
