# Window transfers on macOS 27.3

## Fix verified on December 17, 2026

On macOS 27, NativeColumns uses Mission Control to move windows. It identifies the thumbnail by its `wid` attribute and verifies the owner and frame in WindowServer. The horizontal order of Spaces determines the destination.

In the WindowManager Accessibility tree, the position of each Space represents its center. The Spaces bar expands during the drag. NativeColumns tracks the changing geometry and waits for transfer confirmation before it closes Mission Control or returns the pointer. Without confirmation of destination membership, it preserves the saved layout.

| Test | Destination | Result |
|---|---|---|
| Panel with NcC, a separate app | 1 → 2, floating | NativeColumns and an external observer verified the transfer |
| Panel with NcC | 1 → 3, tiled | NativeColumns and an external observer verified the transfer |
| CLI with a temporary window | 1 → 2 | Eight readings at the destination, 2.415 s |
| CLI with a temporary window | 1 → 3 | Eight readings at the destination, 2.497 s |

Space 1 stayed active. CLI timings include verification. The panel test used the transfer buttons. Global shortcuts use the same manager code path but still need a physical keyboard test.

For macOS 27 compatibility, the [Hammerspoon report](https://github.com/Hammerspoon/hammerspoon/issues/3897) describes the Accessibility tree change. [Spaceballs](https://github.com/moltenbits/spaceballs/blob/main/Sources/SpaceballsCore/MissionControlAX.swift) documents thumbnail coordinates and [transfer verification](https://github.com/moltenbits/spaceballs/blob/main/Sources/SpaceballsCore/MissionControlDropVerifier.swift).

## Before the fix

On December 17, 2026, the failure occurred in NativeColumns 0.34 with the local column restoration fix. Space 1 used tiling and Space 2 used floating windows. A test monitor queried Mission Control every 100 ms to identify the Spaces that contained a single AppKit window.

## Reproduce the failure in the installed app

1. Open a temporary standard window. In **General**, verify that it has focus in the tiled layout.
2. Select **Atajos → Enviar ventana → Escritorio siguiente**.
3. Verify that the window belongs only to Space 2 and that Space 1 stays active.

The panel showed “Enviando al escritorio 2…” followed by “No se pudo confirmar el destino. Comprueba Mission Control.” The window stayed in Space 1 until it closed. The test used the panel button, not the global shortcut.

## Diagnosis

In this version, a `true` result from `NCRequestMove` means that it created the operation and requested execution without an exception. `Manager.confirmMove` queries the destination immediately and up to 12 more times at 80 ms intervals. It updates the layout record only after it verifies destination membership.

In two independent trials, the test app itself requested the same transfer through SpaceBridge. One trial kept the original release behavior. The other kept the operation alive for five seconds. Both returned `true`. The window stayed in Space 1 for the six seconds after each request, until it closed. Neither the extra delay nor retention of the operation resolved the failure.

A repeat panel test targeted Space 3 directly. That Space used tiling. The panel showed the same error and the window stayed in Space 1 until it closed. The failure affected both destination modes.

The earlier private operation remains available but did not move another app’s windows on this Mac. NativeColumns retains it for macOS versions before 27. The tests required no changes to SIP.
