# NativeColumns 0.64

NativeColumns is a **scrolling tiling window manager for macOS**, written in Swift.

Windows sit side by side in columns. When you run out of screen space, the layout extends horizontally instead of squeezing the columns to fit. As you switch columns, the view scrolls just enough to reveal the focused column.

[**niri**](https://github.com/niri-wm/niri) inspired the horizontal layout. [**OmniWM**](https://github.com/OmniNull/OmniWM) inspired how NativeColumns sizes windows and moves them between columns.

## Design goals

- **Keep it native.** Use AppKit and SwiftUI for the interface. Leave Spaces, Mission Control, and full-screen windows to macOS.
- **Keep navigation snappy.** Respond to each keypress, even during a quick change of direction mid-animation. Keep the motion smooth enough to follow the focused window.
- **Design for agents first.** Give agents structured access to window state, layout controls, and diagnostics without requiring screenshots or simulated clicks.
- **Make tiling optional.** Keep each Space independent. You can tile windows in one Space and leave them floating in another. When you turn tiling off, windows return to their original positions.

## Try it

### Set up with a coding agent

Paste this prompt into a coding agent that can run commands on your Mac. For manual setup, see [Installation](#installation).

```text
Help me install NativeColumns on this Mac from https://github.com/Fwxzxh/NativeColumns.
If I already have a checkout, use it without changing my files. Otherwise, clone the repository.
Read README.md and docs/SIGNING.md. Verify the requirements. Look for an existing installation.

Run the unit tests. Ask before you create a signing identity, quit a running copy, or replace an installation.
Reuse the existing signing identity for updates. Build the app and install it in ~/Applications.
Verify the signature and open the installed app. Let me handle certificate trust and Accessibility prompts.

Read Skills/nativecolumns/SKILL.md. Run the installed CLI with --debug status and report what you verified.
Ask before you move windows, switch Spaces, change settings, or run live desktop tests.
```

### Try three windows

1. Open an editor, a browser, and a terminal in the same Space.
2. Press **⌥T** to arrange the windows in columns.
3. Press **⌥←** or **⌥→** to switch columns. The menu bar icon shows which column has focus.
4. Press **⌥⇧T** to restore the original window positions.

While tiling is active, **⌥←** and **⌥→** can override the shortcuts for moving between words. To change the shortcuts, press **⌃⌥,** and select **Atajos → NativeColumns**.

## Agent-first workflow

NativeColumns includes a JSON CLI and a local [Model Context Protocol (MCP) server](docs/automatizacion.md#mcp-local-para-agentes). An agent can find a window by app name, focus it, rearrange columns, and verify the result.

For example, ask your agent: *“Why is my editor floating? Inspect the window rules and explain which one applies. Do not change anything.”*

With NativeColumns running, these CLI commands inspect the layout and diagnose problems without moving windows:

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" overview
"$ncwm" windows explain
"$ncwm" --debug status
"$ncwm" --debug performance
```

`windows explain` checks the focused window. `--debug performance` reads the last saved navigation report, which can predate the current session.

For read-only MCP access, configure your client to run the installed executable with `mcp --read-only`. Without that flag, agents can change focus, layouts, and settings. The flag does not restrict separate shell commands.

See the [agent skill](Skills/nativecolumns/SKILL.md) for commands and the [diagnostics guide](docs/agent-diagnostics.md) for debugging and performance measurements.

## Installation

NativeColumns supports a single display on macOS 14 or later. To build it, you need Swift 6.2 or later and the Xcode command line tools.

Run the following commands from the repository root. Set up local code signing once per Mac. If macOS asks you to trust the certificate, [verify its name and fingerprint](docs/SIGNING.md) first.

```sh
Scripts/setup-signing.sh
```

Run the tests and build the app:

```sh
swift test
Scripts/package.sh
```

If you are updating NativeColumns, keep the same signing identity. Quit the previous version with **⌃⌥Q** before you copy the new build.

```sh
mkdir -p "$HOME/Applications"
ditto .build/NativeColumns.app "$HOME/Applications/NativeColumns.app"
open "$HOME/Applications/NativeColumns.app"
```

Open **System Settings → Privacy & Security → Accessibility**. Grant access to the copy of NativeColumns in `~/Applications`. If macOS prompts you to restart the app, reopen it.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌥⇧← / ⌥⇧→ | Stack the window in the adjacent column or split it into a new column |
| ⌃⌥T | Switch between rows and tabs in the focused column |
| ⌥↑ / ⌥↓ | Focus another row or tab |
| ⌥⇧Space | Float the focused window or return it to the layout |
| ⌥⇧F | Expand the window to the full width of the Space or restore its previous width |
| ⌃⌥Space | Find a window across all Spaces |

If the windows are too tall to stack, **⌥⇧←** and **⌥⇧→** swap entire columns. Use **⌥[** or **⌥]** to stack windows without that fallback.

**Quitting with ⌃⌥Q restores only the active Space.** To restore multiple Spaces, press **⌥⇧T** in each one before you quit.

## Limitations

NativeColumns is experimental.

- **Displays and Spaces:** Only one display and regular Mission Control Spaces are supported. Full-screen Spaces stay under macOS control.
- **Windows:** Windows must support both movement and resizing. NativeColumns skips dialogs, minimized windows, and windows shared across Spaces. Apps can also restrict window sizes or prevent offscreen movement.
- **Agent access:** MCP requires the app to be running with Accessibility access. `--debug status` reports `cliAccessibility` for the calling process, not the running app.
- **Window state:** `overview` can return a saved layout or only settings for an inactive Space. Inspect `source` before you rely on the result. Hidden or minimized windows can be missing.
- **Space switching:** Agents can switch to Spaces 1–10 only with the corresponding numbered shortcuts enabled in Mission Control.
- **macOS updates:** NativeColumns uses private APIs to identify windows and work with Spaces. System updates can break these features.

## Documentation

The guides are currently in Spanish.

- [User guide](docs/uso.md) — shortcuts, window rules, and layout recovery
- [CLI and MCP](docs/automatizacion.md) — window queries, automation, and read-only access for agents
- [Motion and performance](docs/movimiento.md) — navigation latency and diagnostics
- [Development](docs/DEVELOPMENT.md) — architecture, tests, and continuous integration

[Changelog](CHANGELOG.md) · [Roadmap](docs/ROADMAP.md)
