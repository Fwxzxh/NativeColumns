# Development guide

The package requires Swift 6.2 or later, macOS 14 or later, and the Xcode tools.

Before you package the app for the first time on each Mac, configure the [local signing identity](SIGNING.md). For build and run instructions, see the [user guide](../README.md).

## Architecture

| Path | Responsibility |
|---|---|
| [Columns](../Sources/Columns) | Handles geometry, rules, navigation, and movement. Its tests do not require Accessibility permission. |
| [Manager.swift](../Sources/Preview/Manager.swift) | Coordinates shortcuts, observers, Space changes, the cache, and window frame updates. |
| [Windows.swift](../Sources/Preview/Windows.swift) | Identifies windows, checks the desktop, and applies changes through Accessibility. |
| [Focus.swift](../Sources/Preview/Focus.swift) | Tracks focus and manages the focus outline and status icon. |
| [SettingsView.swift](../Sources/Preview/SettingsView.swift) | Hosts the SwiftUI panel in an NSPanel that does not activate the app. |
| [Configuration.swift](../Sources/Preview/Configuration.swift) | Manages per-Space settings, validates margins, and handles JSON commands. |
| [Keyboard.swift](../Sources/Preview/Keyboard.swift) | Reads system shortcuts and stores the settings for sending windows in the app domain. |
| [SpaceBridge](../Sources/SpaceBridge/SpaceBridge.m) | Requests a move through SkyLight. Manager checks the result against the target Space. |
| [Skill](../Skills/nativecolumns/SKILL.md) | Tells agents how to read and edit supported settings. |

## Local state

In `~/Library/Application Support/NativeColumns/`, `configuration.json` stores modes, margins, and optional rules for each app. The `--config` command locks the file, writes changes atomically, and notifies the app. UserDefaults stores visual settings.

In `frames.json`, Journal keeps original frames, desktop snapshots, exceptions, and individual references separate. Before the engine reuses a reference, it checks the window identity. When a window rejoins the layout, [Floating.swift](../Sources/Columns/Floating.swift) inserts the missing row or column into the current layout. The engine recalculates frames with the current margins and minimum sizes. Optional fields let the engine read older backups.

Version control excludes session data, binaries, raw local profiles, and logs. The navigation profiles in this directory are summaries.

## Preview the layout without moving windows

- `swift run native-columns` shows the calculated columns in Terminal without moving windows.
- `swift run native-columns --watch` updates the preview each time you switch Spaces. Ctrl+C stops the updates.

## Continuous integration

The [GitHub Actions workflow](../.github/workflows/ci.yml) runs [Scripts/ci.sh](../Scripts/ci.sh) on macOS 26 for pushes and pull requests. You can also start the workflow manually from the default branch. An update to the same ref cancels the previous run.

The script runs the Swift tests serially and builds the app in Release mode. It checks the ad hoc signature, identifier, version, and icon. It also checks the packaged CLI with temporary settings. The local output is `.build/ci/NativeColumns-ci.zip`. Each successful run stores the ZIP as a test artifact for seven days.

`Scripts/package.sh --ci` does not access the keychain. To install the app on your Mac, run `Scripts/package.sh` without that argument.

CI excludes tests that require visible windows, actual panel order, or a temporary status button. To include these tests, use an unlocked graphical session with one display and at least one normal window. Run this command:

```sh
NC_TEST_MENU=1 NC_TEST_VISIBLE_MAP=1 NC_TEST_WINDOW_ORDER=1 swift test --no-parallel
```

Run the navigation and MCP checks separately with the manager open.

## Check your changes

1. Run `swift test`. Then run `Scripts/package.sh`. Check the signature with `codesign --verify --strict .build/NativeColumns.app`.
2. With the app closed, run `.build/NativeColumns.app/Contents/MacOS/NativeColumns --check-hotkeys`. Compare the number of registered shortcuts with the total.
3. Open the app. Check Accessibility permission. Press ⌥⇧L to toggle the mode. Check that the icon changes and the mode on another desktop stays the same.
4. Stack two windows next to a full-width column. Adjust their heights. Detach a row with ⌥⇧Space. Move it. Return it to the layout. Check the order, heights, and scroll position. Detach it again to check its floating frame.
5. Detach both rows. Return them in reverse order. Repeat after you restart the app. Repeat again after you close a neighboring window.
6. Switch focus rapidly. Test **Reduce Motion** (Reducir movimiento). Check that the outline disappears in floating mode or with only one window left.
7. Check the panel with and without permission in both light and dark mode. Check the margins with `--config show`. Restore the previous values.

## CLI checks

After `swift test`, run `python3 Scripts/test-agent.py`. The test uses a temporary directory with `CFFIXED_USER_HOME`. It checks isolation before it writes rules. It accepts the path to the signed executable as an optional argument.

On macOS, check `layout show` with the app open, one tabbed column, and one full-width column. To test capture, start `windows watch --bundle ID --timeout 10`. Open two windows in that app. Repeat with `--next`. Check that the command returns only the first window.

## Test window rules

1. On a tiled desktop, create a rule for normal windows of a test app. Set the initial width to 60%.
2. Open another window. Adjust its width. Switch focus. Check that the width stays the same.
3. Create a floating rule that matches part of a window title. Check that only the matching window leaves the columns.
4. Change the title. Test a modal dialog too.
5. Detach a window manually. Edit the general rule. Check the reason in **Reglas**.
6. Repeat after you restart the app. Remove the test rules.

## Test desktop integration

**Caution:** Do not use documents with unsaved changes. Use a temporary window from an app other than NativeColumns.

1. Before and after the test, compare the shortcuts in **Atajos → macOS** with those in Mission Control.
2. Send the window to the next desktop. Check that the active desktop stays the same.
3. Use the macOS shortcut to visit the target desktop. Send the window back.
4. Check the limits at the first and last desktops.
5. Disable an optional shortcut. Check that the app releases it.

## Measure window placement and focus return

Use the same desktop and focused column for each run. Activate a test app with no windows. After 400 ms, show a standard window in the center of the screen. Sample its frame in WindowServer every 6 ms.

When the window first appears, start the timer. When the horizontal position and width each differ from their final values by less than 20 points, stop the timer. Record whether the position changes before the width. AppKit can animate the window a few more points after placement.

Close the window without quitting the app. Measure the time until the previous app returns to the front. Repeat from a full-width column and from a tabbed column. At the end, compare the order, groups, widths, and tab modes of the saved desktops.

For an animated opening, measure two times separately: time to the entry edge and time to animation completion. Check that the frame does not flash in the target column before it reaches the edge. The new window must keep its width as it moves beside the previous window. If the app limits window size offscreen, an intermediate adjustment on the desktop is acceptable.

Repeat with **Reduce Motion** to check direct placement.

## Minimize windows and switch desktops

With two tiled apps, record the frame of a temporary window. Minimize the window. Reactivate it from the Dock. Compare its frame with the original. Repeat with ⌘H to hide the app instead.

If the window returns in the background, its column can stay at the edge until the window receives focus.

Repeat after a delay of more than 15 seconds and with Space changes. Check that a click in another window or an active dialog prevents automatic focus recovery.

WorkspaceTests simulates 1,000 switches between four desktops and a one-hour absence with grouped windows. Mission Control integration requires a separate check on macOS.

## Scroll from Mail

Use three columns at 50% width each: Spotify, Mail, and a tabbed column with Slack and Discord. Start with Spotify and Mail visible. Record the horizontal position in WindowServer as you press ⌥→ twice and then ⌥← twice. Let each transition finish before the next keypress.

The first keypress in each direction changes only the focus. On the second keypress, check that Mail moves through intermediate positions. Check that the target receives focus at the end. Measure the delay before the first movement separately from the pauses between positions.

Start again from Mail. Reverse direction before the last frame. Mail must keep focus. Repeat with a click on a panel that does not activate. Check that the pending target does not take focus. Also test desktop switches and **Reduce Motion**.

## Navigation and movement checks in 0.44

With the session unlocked, install a signed build as described in [SIGNING.md](SIGNING.md). Check the signing identity. Check that the open app and CLI have the same version. Use a test desktop with three columns and two tabs in the third column. Before you start, record the original desktop, focus, tab, and write mode.

1. Compare `overview` with `layout show --space N`. Check that `find` returns all matches without a desktop switch. Check that `focus` returns `ambiguous_window` for an ambiguous name.
2. Activate a tab with `focus --space N --column 3 --tab 1`. Check the focus and selection with `overview --space current`. Test `navigate next-tab` and `navigate previous-tab`. Check that hidden tabs and offscreen columns have no `visiblePoint`.
3. Navigate through all three columns in both directions. Check `wait --settled` after a direction reversal and during a focus transfer from Mail. At the end, check that actual focus, selection, and positions agree.
4. Use the write modes in this order: parallel, adaptive, adaptive, parallel. Before each run, reset telemetry. Start `telemetry sample --seconds 10` in another terminal. Keep the same order, intervals, and tab selection. Record usable samples, overlap episodes, overlap depth and duration, `workMs`, write errors, and the proportion of late cycles. Do not compare raw counts alone. Do not treat polls as displayed frames.
5. Restore the original write mode, tabs, and focus. Check the active desktop and column order.

## Computer Use and MCP tests

With the signed app open, the navigator closed, and the desktop stable, run these commands:

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
python3 Scripts/check-mcp.py "$ncwm"
swift Scripts/check-navigator.swift
```

The first test checks negotiation, permissions, and responses in both modes without changes to focus. It reports the median and maximum for ten reads of all desktops. To compare versions, keep the same windows and apps open.

The second test requires Accessibility permission for the test process. It opens the panel and checks the search field focus and AX roles. If multiple desktops exist, it previews another desktop with AXPress. It closes the panel and checks that the desktop and focused window stayed the same.

### MCP client and T3 Code since 0.53

With the app installed and open, the Python SDK checks protocol negotiation and the eleven advertised tools. It also checks the desktop query and the search for the active window. The script compares compact JSON byte counts for all desktops, the current desktop, and `context`. It excludes the MCP wrapper and does not count tokens. The script specifies the SDK version and runs with uv.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
uv run Scripts/check-mcp-client.py "$ncwm"
uv run Scripts/check-mcp-client.py "$ncwm" --navigate
```

**Caution:** The second variant can change focus history. It requires a focused window in a tiled layout with at least two columns.

The script visits the current desktop and focuses a neighboring column. If focus stays there, the script returns to the original window ID. At the end, it compares the columns and focus. It also checks that `ensure_visible` returns a point inside the original window. The reported latency measures each call from the local client.

To check registration in T3 Code, use a session that shows the NativeColumns tools. Ask the agent to call `overview` directly. Have it locate the active window with `find` and compare its ID with the result of `wait_settled`. The script tests the process over stdio independently of the agent’s tool catalog.

### Navigation sessions

**Caution:** Do not use the keyboard or mouse during the test. The test temporarily changes focus.

With two columns or one column with multiple tabs, run `python3 Scripts/check-sessions.py "$ncwm"`.

One session observes a focus change from another session. It checks that it cannot undo the change and that the UUID works only once. The second session restores the original focus. The test then compares the entire desktop layout. The MCP client option `--navigate` also covers session start, cancellation, and restoration.

To check Mission Control, choose another desktop with an active shortcut. Pass its number as the second argument. For example, from desktop 4, run `python3 Scripts/check-sessions.py "$ncwm" 10`. The test must return to the original desktop without mistaking the synthetic shortcut for additional activity.

### Focus outline order

In a session with WindowServer, run `NC_TEST_WINDOW_ORDER=1 swift test --filter focusOutlineStaysBelowOverlays`.

The test creates temporary panels without activating them. It checks the outline order relative to a normal dialog and a floating panel. It repeats this check as it switches target windows, redraws the same outline, and shows it again.

### Measure window search performance

The benchmark requires Swift, uv, and NativeColumns 0.55 or later. NativeColumns must be open with Accessibility permission.

Select 1 to 16 app names or identifier fragments. To compare runs, keep the windows and the Mac’s lock state unchanged.

```sh
uv run Scripts/benchmark-agents.py Slack Discord --tokens
uv run Scripts/benchmark-agents.py Slack Discord --ax --runs 10 --tokens
```

The first variant queries WindowServer directly. Results can include auxiliary and minimized windows. The second queries windows through Accessibility. It requires an unlocked session and Accessibility permission for the Swift process.

Both variants keep the manager open so that all three strategies see the same layout. The native query uses no data from the manager. The MCP client starts the installed executable with `mcp --read-only`. To select another copy, use `--binary RUTA`.

Each strategy lists candidate window IDs for the specified apps. The macOS adapter supports one batch query. MCP supports one `find` query per name or one `context` query per batch.

By default, the benchmark runs one warm-up round and five measured rounds. It rotates the starting order. Measurements exclude interpreter startup and MCP negotiation.

The process exits with an error under any of these conditions:

- The set of IDs changes for any strategy.
- The list is incomplete because of truncation.
- MCP finds no matches.
- The two MCP methods disagree.

The benchmark reports these metrics:

- `ms` measures the total query time from the client. `calls` counts requests to the adapter or server, not internal macOS calls.
- `bytes` measures compact UTF-8 JSON. `--tokens` counts tokens in the same JSON locally with o200k_base. The first run can download the vocabulary. The counts exclude model instructions, schemas, the RPC wrapper, and duplicate copies of the same response.
- `onlyHere` and `missingVsContext` count differences in IDs relative to `context`. Differences show that the results cover different windows. The counts do not identify the correct IDs.

The benchmark does not store window titles or content. The strategies do not take screenshots, change focus, or interact with controls. The benchmark measures window discovery, not a complete visual task or the cost an agent bills.

### Test animations without reinstalling the app

Use one display with at least one visible normal window that belongs to the desktop. `NC_TEST_VISIBLE_MAP=1 swift test --filter floatingMapReadsVisibleWindows` checks geometry reads and drawing without moving windows.

`NC_TEST_MENU=1 swift test --filter statusButtonRetargetsInFlight` creates a temporary menu bar button. It checks mid-animation reversals, rapid changes, and layer cleanup.

Run `swift run native-columns --menu-lab` to compare A and B until you close the panel. Both indicators use the same production renderer. Desktop 4 includes the monitor bar. Desktop 10 shows a two-digit number. Desktops 5 and 6 simulate floating layouts. To check layers and orientation, run `NC_TEST_MENU=1 swift test --no-parallel --filter MenuSlideTests`.

In a graphical session, run `swift run native-columns --preview-menu`. For 18 seconds, the debug build shows a second temporary indicator. It cycles through tiled layouts 1 and 4, floating desktop 5 with two windows, and empty desktop 6. To stop the preview early, click the test indicator.

The preview uses the native style at 1× and respects **Reduce Motion**. It does not switch desktops or start another manager. The preview lets you evaluate the button animation. To check synchronization with Mission Control, test the installed app.
