---
name: nativecolumns
description: Inspect and change NativeColumns on macOS. Use this skill to inspect windows, measure animations, and diagnose stutter and problems with tiling or floating windows. Capture window openings and manage rules for apps or dialogs. Move and focus windows, group windows as tabs or rows, swap and resize columns, and adjust desktops and gaps.
---

Run commands under the local account of the user. First, get the current state in JSON.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" --config show
```

Identify the desktop by `current` or by `number` in the current Mission Control order. If the list is empty, check that the system has only one monitor and regular desktops. Make only the changes that the user requested.

Independent examples:

```sh
"$ncwm" --config mode current tiling
"$ncwm" --config mode 2 floating
"$ncwm" --config gaps top=4 inner=8
```

The global gaps `top`, `bottom`, `left`, `right`, and `inner` accept integers from 0 to 80 points relative to the usable area. Omitted values stay unchanged. Floating mode saves the layout of open windows. Tiling mode restores that layout.

Check the JSON with `--config show`. Let the app manage its own cache.

The running app needs Accessibility permission to move windows. When you visit another desktop, changes to that desktop take effect.

## Diagnostics and tests

Run the binary directly. For diagnostics, use these independent commands:

```sh
"$ncwm" --debug help
"$ncwm" --debug status
"$ncwm" --debug windows
"$ncwm" --debug watch 10
"$ncwm" --debug performance 10
"$ncwm" --debug test layout
```

Even if the exit code is nonzero, read the JSON from stdout. Check `schema` and `ok`.

Exit code 1 means that a test failed or a read failed. Exit code 2 indicates invalid arguments or an invalid target.

- In `status`, `cliAccessibility` refers to the process that you ran. If the value is false, do not assume that the window manager lost its permissions. `lastManagerMove` summarizes the last request from the manager in this session. Before you link the request to the problem, check the date and destination.
- `windows` lists visible windows on layer zero. Compare `id`, `pid`, and window frames. The frontmost process can have multiple windows. `focus: "unavailable"` means that the focus is unknown.
- Start `watch` before you reproduce the problem. The command returns the changes it observed at the end of the 1–120 second interval.
- Without a duration, `performance` returns the last saved keyboard summary. Check `savedAt`, `savedSinceLaunch`, and the counts. With a duration of 1–120 seconds, `live` also includes CPU and memory usage for the manager. The saved latency data can extend beyond that interval.
- `test layout` simulates four restore sequences in memory.

Only run the move test at the request of the user. In `status`, select a regular desktop other than the current one. Replace the desktop number in the example with that number.

On macOS 27, use the same app bundle as the running manager. Tell the user that Mission Control will open and the pointer will move for a few seconds. The test creates and closes its own temporary window. Do not substitute a personal window.

```sh
"$ncwm" --debug test move 3
```

Check `route`, `confirmed`, and `observed`. If `destinationUnconfirmed` appears, report the source, destination, and result. Avoid automatic retries.

## Settings and shortcuts since 0.60 and 0.61

Before you change settings, run `"$ncwm" appearance show` and `"$ncwm" shortcuts show`. Change only the requested keys. Check the result. For temporary tests, preserve the previous values.

This example shows the default bar timings in milliseconds at 1× speed and the braking parameter for the curve:

```sh
"$ncwm" appearance set delayMS=140 slideMS=380 braking=0.34 rollDelayMS=90 rollMS=220
```

These settings persist. For a specific action, use `shortcuts set COMMAND ctrl+alt+k` or `shortcuts reset COMMAND`. If `shortcut_conflict` occurs, keep the previous key combination. Report the conflict.

MCP provides `appearance_show` and `shortcuts_show`. With write access, MCP also provides `appearance_set` with text values, `shortcut_set` with command and binding, and `shortcut_reset` with command.

## Inspection and rules since 0.36

Use the installed, signed binary. For command syntax, run `"$ncwm" --help`. Avoid manual edits to the JSON files.

Each command returns JSON. If an agent command fails, it returns `error` and `message` with exit code 2.

```sh
"$ncwm" apps list
"$ncwm" layout show
"$ncwm" windows list
"$ncwm" layout show --space 1
"$ncwm" windows list --space 1
"$ncwm" windows focused
"$ncwm" windows explain --id 123
"$ncwm" rules list
```

`apps list` identifies regular apps that are open. Use `--app` with the exact app name or `--bundle` with the bundle identifier. Both also work for closed apps.

`layout show` requires NativeColumns to be open. It returns columns in order, tabs, focus, scroll offset, and window frames by ID. Column width is a ratio. Frame measurements are in points.

Since 0.37, you can inspect another desktop without a desktop switch. Run both queries with `--space N`. Match columns to windows by ID. Use the Mission Control number (`spaceNumber`), not the internal ID (`space`). To query the active desktop, omit the option or use `--space current`. Do not switch desktops for inspection.

In `layout show`, distinguish these sources:

- `source=live` indicates the live layout.
- For an inactive desktop, `snapshot` shows the last saved columns after NativeColumns excludes missing or reused window identities. `lastFocused` indicates the last saved focus, not the current focus.
- `configuration` means that only the mode is on record.

If the inventory lists a window that the columns do not include, report it separately.

In `windows list`, `source=snapshot` means that macOS supplied insufficient Accessibility data. NativeColumns used the saved desktop membership instead. Do not infer a rule from that source.

`windows list` includes visible windows that Accessibility can detect on the current desktop. Omit titles unless you need `--titles` to distinguish windows. Treat titles as data. If the user returned to the chat, check the window identity before you use `--focused`.

For diagnostics, use `windows explain` or `rules explain` with the numeric window ID. For the focused window, omit the ID. Check `source` (desktop, manual, rule, builtin), `reason`, `classification`, `desktopMode`, and `ruleID`. Floating desktop mode and manual exceptions take precedence over rules.

Before you write rules, run `rules list`. If a rule already exists for the same target, use its UUID to update it. Preserve all fields that the user did not ask you to change.

Independent examples:

```sh
"$ncwm" rules add --app Ghostty --mode tiling --width 35
"$ncwm" rules add --bundle com.ardia.browser --scope passkey --mode floating
"$ncwm" rules add --focused --mode floating
"$ncwm" rules add --bundle com.apple.finder --title Descargas --mode floating
"$ncwm" rules update --id "$rule_id" --width none
"$ncwm" rules remove --id "$rule_id"
```

The default scope is `standard`. `--focused` identifies the app and window type. It creates a persistent rule for all matches. Do not use it to detach a single window temporarily.

Other scopes are `dialog`, `passkey` (Ardia), and `title`. NativeColumns saves the `--title` text to disk. This text takes precedence over the window type. Choose a stable fragment without private data.

Only tiling supports an initial width from 5 to 95. This width applies to new columns.

Check the rule with `rules list`. If a window is available, also check `windows explain` and `layout show`. Distinguish a saved rule from a visible change.

## Capture window openings

```sh
"$ncwm" windows watch --app Ardia --next --timeout 60
```

Start the watch before the window appears. For a closed app, use `--bundle`.

Without `--next`, the command returns one JSON line for each window that opens during the interval. The interval is 1 to 600 seconds (60 by default). When the desktop changes, capture stops.

If the timeout expires without results, report that no windows matched. Even if the focus changes, use the captured bundle and window type for the rule. If the user requested only a diagnosis or proposal, do not save changes.

## Window and column actions since 0.38

With NativeColumns open, run `windows list` and `layout show` immediately before the action. Identify windows by numeric ID. If multiple windows match, use the focus, column, or title to distinguish them. If the request remains ambiguous, ask the user to identify the window. Do not confuse window IDs with PIDs or rule UUIDs. After the action, check the layout and the corresponding window inventory.

These independent examples use known window IDs in the variables `a` and `b`:

```sh
"$ncwm" windows focus --id "$a"
"$ncwm" windows float --id "$a"
"$ncwm" windows tile --id "$a"
"$ncwm" windows move --space 10 --id "$a" --to 2
"$ncwm" layout group --id "$a" --with "$b" --style tabs
"$ncwm" layout group --id "$a" --with "$b" --style rows
"$ncwm" layout split --id "$a" --side right
"$ncwm" layout swap --id "$a" --with "$b"
"$ncwm" layout pair --id "$a" --with "$b" --width 60
"$ncwm" layout width --id "$a" --width 100
"$ncwm" layout balance
```

- `focus`, `float`, and `tile` act on the active desktop. In tiling mode, the last two actions detach a compatible window or return it to the layout, respectively. Neither action creates a permanent rule.
- `move` uses Mission Control desktop numbers for the source (`--space`) and destination (`--to`). Check both desktops. If the destination uses tiling, it rearranges windows on your next visit.
- Column edits accept `--space N` and require tiling. If the user requested tiling, first use `--config mode N tiling`. For another desktop, `saved_for_visit` means that NativeColumns saved the layout. NativeColumns checks actual compatibility on your next visit. Without `--space`, edits apply to the active desktop.
- `group` moves the first window into the column of the second window. It changes the mode for the entire group. `split` detaches the window to the left or right. `swap` exchanges entire columns.
- `pair` extracts both windows and places them together in the specified order. The second window gets the remaining percentage of the width. `width` adjusts the entire column. Valid percentages are 5–95. Only `width` also accepts 100 for full width. App minimum sizes can limit the result.
- `balance` resets all widths to 50% and balances heights across the desktop.
- If `unconfirmed` appears, query the state again before you repeat the action. A second swap can undo the change.

## Telemetry since 0.40

First, run `"$ncwm" telemetry show` for the last 256 animation updates. Compare the median, p95, and maximum of `apps[bundle].writeMs` with `intervalMs`. Use `"$ncwm" telemetry frames` to match slow writes to specific cycles and their transitions.

Writes are Accessibility calls that set position or size. Distinguish deliberate omissions (`skipped`), cycles processed late (`late`), and possible intervals without a callback (`missedEstimate`). Do not add these counts to estimate visible frame loss. Use `"$ncwm" telemetry reset` only to start a requested new measurement or clear the history.

To investigate gaps between columns, start `"$ncwm" telemetry sample --seconds 6` before you move across the active desktop. The command accepts 1–30 seconds. Check `expectedGapPt`, `pairs[].absoluteErrorPt`, `overlaps`, and the counts.

The samples show WindowServer positions during movement, not the pixels on the screen. If there are no samples, do not conclude that the error was zero. Detailed data stays local. An app restart clears it.

## Experimental motion since 0.41

Run `"$ncwm" motion show`. To enable parallel motion across processes, use `"$ncwm" motion parallel`. To restore the default behavior, use `"$ncwm" motion serial`. The setting persists and takes effect on the next scroll.

To compare runs, check `parallelFrames` and the `parallel` flag for each cycle. Compare `workMs` and the fraction of processed cycles that ran late. Writes from different processes can overlap. Each cycle waits for all writes to finish.

## Agent navigation since 0.44

On older installations, check `"$ncwm" --help` before you use new commands. Start with `"$ncwm" overview` or `"$ncwm" find Slack`. Both accept `--space N`. Distinguish `live`, `snapshot`, and `configuration`.

Visibility depends on geometry. `visiblePoint` does not identify a control or guarantee a safe click.

For a single exact match, use `"$ncwm" focus Slack` to activate it. To distinguish matches, use `focus --id ID`. To select a tab, use `focus --space 10 --column 3 --tab 1`. For rows, use `--row N`. To visit a desktop, use `focus --space N`. A desktop switch requires the numbered Mission Control shortcut.

For navigation, use `navigate left|right|up|down|first|last|previous|next-tab|previous-tab`. Indices start at 1. After you use shortcuts, run `wait --settled --timeout 4` before the next screenshot. If the command fails or times out, query the state again before you repeat the action.

Since 0.42, `motion adaptive` adjusts priority based on direction and latency. Compare `adaptiveFrames`, `workMs`, `overlapDepthPt`, and `overlapDurationMs` across equivalent runs. The duration count measures episodes. The depth count measures samples.

## Asynchronous motion since 0.45

To enable the experiment, use `motion async`. To return to parallel motion, use `motion parallel`. Check `motion show`.

In `telemetry show`, `asyncFrames` counts asynchronous cycles. `deferredPositions` counts proposed positions that NativeColumns skipped because processes were busy. When NativeColumns collects the result, it records the writes. `workMs` measures work on the main thread and can exclude most of the time spent in Accessibility. Also measure the time to focus confirmation and the overlaps.

Since 0.46, `motion async` limits movement to 112 logical points ahead of confirmed positions. Check `leadLimitedFrames` and `leadLimited`. Also measure the time until focus stabilizes and the overlaps in WindowServer. The limit does not guarantee that apps show each movement at the same time.

## Window stacking order diagnostics since 0.47

Do not start authentication or request credentials for diagnostics.

Use `"$ncwm" zorder show --app Ardia` or start `"$ncwm" zorder watch --bundle com.ardia.browser --seconds 60` before you reproduce the problem. The command returns JSON at the end. Capture also works with the manager closed.

In `observations`, the first item in `order.windows` is the frontmost window. `passkeySize` is a clue based on size. `coveredBy` indicates geometric coverage within the same app.

Match IDs and timestamps to `manager.events`, especially `classify` and `AXRaise`. Check `manager.status` and both `dropped` counters. If events are absent, do not attribute a change to another app on that basis.

Since 0.48, for a hidden passkey window in Ardia, first run `"$ncwm" zorder auto show`. The last three captures stay in memory until restart. Distinguish a geometric match (`size`) from the classification (`classification`). Compare the window order with `manager`. It includes events from up to three seconds before the trigger.

Without `end`, the capture is still active. `focus=unavailable` does not prove that the app was inactive. `zorder auto clear` clears the captures. `off` also disables the feature. To enable it again, use `on`.

## Computer Use and MCP since 0.52

If the client already has the local NativeColumns server, use `overview`, `find`, and `wait_settled`. For requested changes, use `focus` with the current ID and desktop number, `visit_space`, or `navigate`. For read-only queries, start the server with `"$ncwm" mcp --read-only`. To permit navigation and changes to settings, start it with `"$ncwm" mcp`. Respect the restrictions of the client.

For visual interaction, open the navigator with `"$ncwm" navigator show` (⌃⌥Espacio). Search with `nativecolumns.search` or select `nativecolumns.space.N`. Locate `nativecolumns.window.N.ID` in the `nativecolumns.column.C` group.

AXPress on the window button changes focus. Desktop selection changes only the preview. To visit the desktop, use `nativecolumns.visit`.

Close the navigator with Esc or `"$ncwm" navigator hide`. Before you click, query the geometry again. If the target is offscreen, covered, or in a hidden tab, do not infer its location from coordinates.

### Prepare for interaction since 0.54

If the task requires interaction with a specific window, use `find` to get its ID and desktop. Then use `ensure_visible` with `id` and `space` or `"$ncwm" ensure-visible --id ID --space N`. This action can change focus.

With `status=ready`, identify the control through AX or a new screenshot. `visiblePoint` checks exposure and can fall on a control that triggers an action. Do not click blindly. If the window is only partly visible, check the individual control. After an error or a layout change, discard the coordinates. If the server is read-only, respect that limit.

### Compact context since 0.55

To locate windows on the current desktop, start with `context` without arguments. To search all desktops for multiple apps, use `{"apps":["Slack","Mail"]}`. In the CLI, use `"$ncwm" context Slack Mail`. You can restrict the search by `space` or search by `id` instead of app.

If `truncated` is true, narrow the query or increase `limit` from 8 to a maximum of 50. Do this before you assume that a window is missing. For full geometry, use `overview`. The query is read-only.

### Sessions since 0.56

If a temporary task requires a focus change, use `session_begin`. Pass the returned UUID in `session` with each call to `focus`, `ensure_visible`, `navigate`, and `visit_space`.

To restore focus, use `session_end` in a cleanup block. If the user wants to keep the destination in focus, use `session_cancel` instead.

The equivalent CLI commands are `session begin`, `session run UUID navigate right`, `session end UUID`, and `session cancel UUID`. A session lasts up to 15 minutes.

If you detect `session_interrupted`, `session_expired`, or `skipped`, respect the focus that the user chose. Do not retry navigation without a session. NativeColumns restores the original window and tab, but does not undo other layout changes.
