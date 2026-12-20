# CLI and MCP

[NativeColumns](../README.md) · [User guide](usage.md) · [Agent diagnostics](agent-diagnostics.md)

## Check status without making changes

With NativeColumns open, run these commands in Terminal. The examples in this guide use the same `ncwm` variable.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" --config show
"$ncwm" layout show
"$ncwm" windows list
```

**CAUTION:** To restrict an agent to queries, use `mcp --read-only`. Without `--read-only`, an MCP agent can change focus, move windows, and change your settings.

## Settings and rules

The [nativecolumns](../Skills/nativecolumns/SKILL.md) skill describes the commands for inspection, rules, and capture. For the full syntax, see `--help`.

The executable returns JSON and notifies the app of changes. NativeColumns saves settings in `~/Library/Application Support/NativeColumns/configuration.json`.

To investigate a problem, use `--debug help` and `--debug status`. The [diagnostics guide](agent-diagnostics.md) covers restore and move tests, window monitoring, and CPU and memory measurements.

```sh
"$ncwm" --config gaps top=6
"$ncwm" --config mode current tiling
"$ncwm" --config mode 2 floating
```

To find out why a window floats, query the focused window or use its numeric ID. Window queries require Accessibility permission and a standard desktop. Only queries with `--titles` return full window titles.

To change a rule, use the UUID from `rules list`. Write commands return the saved rules and notify the panel.

```sh
"$ncwm" apps list
"$ncwm" layout show
"$ncwm" windows list
"$ncwm" layout show --space 1
"$ncwm" windows list --space 1
"$ncwm" windows explain
"$ncwm" rules list
"$ncwm" rules add --app Ghostty --mode tiling --width 35
"$ncwm" windows watch --app Ardia --next --timeout 60
```

`layout show` and `windows list` accept `--space N` in Mission Control order. With no argument or with `--space current`, both commands query the active desktop. The JSON distinguishes the desktop number (`spaceNumber`) from the internal ID (`space`). App filters and `--titles` also work on other desktops.

`layout show` uses these sources:

- On the active desktop, it queries the open app (`source=live`).
- On other desktops, it compares the last saved layout with the windows still in WindowServer (`source=snapshot`). If the last focused window no longer exists, the result omits it.
- If no saved layout applies, it returns the mode from the settings (`source=configuration`).

The list can include windows outside the columns, even minimized windows. If Accessibility data is incomplete, the classification can appear as pending or come from the saved layout. Each frame has a window ID and uses points.

`windows watch` checks the current desktop for new windows every 150 ms. Without `--next`, it prints one JSON line per new window during the specified period. It can miss short-lived windows, windows on multiple desktops, or windows without Accessibility data. A desktop switch ends the capture.

If the app is not open yet, use `--bundle` with its bundle ID.

### Arrange windows from the CLI

With NativeColumns open, get the window IDs from `windows list`. For a 60/40 split, replace 123 and 456 with the actual IDs. The first window goes on the left. The minimum width for each app can limit the split.

```sh
"$ncwm" layout pair --id 123 --with 456 --width 60
"$ncwm" layout show
```

| Action | Command |
|---|---|
| Focus a window | `windows focus --id 123` |
| Float a window and return it to the layout | `windows float --id 123` and `windows tile --id 123` |
| Move a window from desktop 10 to desktop 2 | `windows move --space 10 --id 123 --to 2` |
| Add a window to another column as a tab or row | `layout group --id 123 --with 456 --style tabs` or `rows` |
| Split a row or tab into a separate column | `layout split --id 123 --side left` or `right` |
| Swap entire columns | `layout swap --id 123 --with 456` |
| Set a column width | `layout width --id 123 --width 65` (5–95 or 100 for full width) |
| Balance all columns and rows | `layout balance` |

Focus and manual floating apply to the active desktop. Window moves and column edits accept `--space N` for the source desktop. Columns require tiling mode.

On an inactive desktop, NativeColumns saves edits for your next visit (`saved_for_visit`). On that visit, it checks which windows are available and their minimum sizes.

NativeColumns checks with macOS that the move succeeded. If you receive `unconfirmed`, check the status before you retry.

## Live settings and shortcuts

While NativeColumns is open, the CLI and MCP read and update the same settings as the panel. The settings persist across restarts. Motion changes apply to the next animation.

Before you change the settings, save the output of `appearance show`. To restore your settings, apply the old values again.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" appearance show
"$ncwm" appearance set delayMS=140 slideMS=380 braking=0.34 rollDelayMS=90 rollMS=220
"$ncwm" shortcuts show
"$ncwm" shortcuts set navigator ctrl+alt+k
"$ncwm" shortcuts reset navigator
```

The menu bar icon immediately shows the focus, active tab, and visible area. Windows and desktop switches keep their animations.

If you use an older profile with `appearance set`, remove `focusMS`, `viewportMS`, and `focusCurve` from the command. NativeColumns keeps the saved values but no longer uses them.

| Setting | Values |
|---|---|
| `delayMS`, `rollDelayMS` | 0–500 ms from the estimated desktop arrival time and the start of the slide, respectively |
| `slideMS`, `rollMS` | 100–650 ms at normal speed |
| `braking` | 0.32–0.95, the horizontal coordinate of the second control point on the curve |
| `style`, `speed` | native, smooth, spring, or instant and a speed multiplier of 0.5–1.5 |
| `mode` | serial, parallel, adaptive, or async |
| `accent` | blue, mint, orange, purple, or pink |
| `thickness`, `manualRadius`, `borderGap` | 1–5, 0–48, and 0–8 points, respectively |
| `compactBar`, `showSpaceNumber`, `outline`, `animateOutline`, `automaticRadius`, `continuousCorners` | true or false |

MCP accepts text values in `appearance_set` (for example, `{"delayMS":"140"}`). `shortcut_set` takes `command` and `binding`. `shortcut_reset` takes only `command`. `shortcuts_show` lists the command names.

The read-only server includes `appearance_show` and `shortcuts_show` but excludes all three write operations.

## Local MCP server for agents

In T3 Code, register a local server named `nativecolumns`. Use the absolute path to the installed executable and the `mcp` argument. To restrict the server to queries, add `--read-only`. If an open session retains the old tool list, check the tools in a new session. See the [SDK tests](DEVELOPMENT.md#mcp-client-and-t3-code-since-053).

In version 0.53 and later, compatible clients also receive `structuredContent`. For `overview`, read `spaces`. For `find`, read `windows`. For all other tools, read the status object directly.

The app executable provides a server that uses standard input and output. NativeColumns must be open and have Accessibility permission.

For clients that use `mcpServers`, replace USUARIO in this example with your local account name:

```json
{
  "mcpServers": {
    "nativecolumns": {
      "command": "/Users/USUARIO/Applications/NativeColumns.app/Contents/MacOS/NativeColumns",
      "args": ["mcp", "--read-only"]
    }
  }
}
```

Read-only mode shares app names, IDs, geometry, and layouts with the client. It provides these tools:

- `appearance_show`, `shortcuts_show`, and `context`
- `overview` (optional `space`)
- `find` (`query` and optional `space`)
- `wait_settled` (`timeout` of 1 to 30 seconds)

**CAUTION:** Unless the agent has permission to change focus, desktops, appearance, and shortcuts, keep `--read-only`.

Navigation mode also provides `ensure_visible` and `focus` (`id` and optional `space`), `visit_space` (`space`), and `navigate` (`direction`). Neither mode lets agents run arbitrary commands or edit rules.

### Measure window search performance

With NativeColumns open, run `uv run Scripts/benchmark-agents.py Slack Discord --tokens`. You can replace the app names with the names of other open apps. When the Mac is unlocked, use `--ax` to compare Accessibility with MCP.

By default, the benchmark queries WindowServer. It only reads data and shows aggregate statistics. See the [methodology](DEVELOPMENT.md#measure-window-search-performance).

### Agent sessions

For a temporary task that requires a focus change, use a session. All three session tools require navigation mode. Read queries work as usual.

1. Call `session_begin {}`.
2. Save the UUID from `session`.
3. Include the UUID in each navigation call (`focus`, `ensure_visible`, `visit_space`, or `navigate`).
4. Even if the task failed, call `session_end {"session":"UUID"}` at the end. To keep the current focus instead, call `session_cancel {"session":"UUID"}`.

The equivalent CLI example requires at least two columns on the desktop, with one to the right of the focused column.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
session=$("$ncwm" session begin | python3 -c 'import json,sys; print(json.load(sys.stdin)["session"])') || exit 1
"$ncwm" session run "$session" navigate right
"$ncwm" session end "$session"
```

NativeColumns keeps the identity of the initially focused window in memory, including its native desktop and process. In a tabbed column, focus returns to the original tab. The session restores only that target. It does not undo changes to other columns, documents, tabs within apps, or window sizes.

- `restored` means that focus returned to the original window. `unchanged` means that the original window was still active.
- `skipped` includes a reason, such as `session_interrupted` or `origin_unavailable`. Leave the current focus unchanged. Do not retry automatically. An interruption after a desktop switch can leave the focus change partially complete.

The session compares the current focus with the last confirmed target. It checks counters for keystrokes, mouse clicks, and scroll events. It stores no text, keys, or cursor coordinates. Detection is conservative, so some automated input can also interrupt the session.

The UUID expires after 15 minutes or on restart of NativeColumns. Even if NativeColumns skips the return, the session ends and the UUID becomes invalid. An agent disconnect does not automatically change focus.

### Compact context

Start with `context` to locate windows without a focus change. This tool also works in read-only mode. App queries accept up to 16 fragments of app names or bundle IDs. A single match is sufficient. The search ignores case. You cannot specify both a window ID and an app list.

| Goal | MCP arguments for `context` | CLI |
|---|---|---|
| Summarize the current desktop | `{}` | `context` |
| Query desktop 10 | `{"space":10}` | `context --space 10` |
| Find multiple apps across all desktops | `{"apps":["Slack","Mail"]}` | `context Slack Mail` |
| Limit results on one desktop | `{"apps":["T3 Code"],"space":4,"limit":2}` | `context "T3 Code" --space 4 --limit 2` |
| Locate a window by ID | `{"id":123}` | `context --id 123` |

Without app or ID filters, the query covers only the current desktop unless you specify another with `space`. The response contains `currentSpace`, `total`, `truncated`, and `windows`. The default limit is 8 matches. You can set the limit from 1 to 50.

Results start with the focused window, then visible windows, then other windows on the active desktop. Windows on other desktops come last. An empty list is valid.

If `truncated` is true, specify a desktop or app, or increase the limit before you rule out a match.

Each result includes the window ID, app, desktop, focus, and visibility. It also includes the column, row, or tab where applicable. Layouts on other desktops can come from a snapshot.

For full geometry, use `overview`. To prepare for an authorized interaction, use `ensure_visible`.

### Prepare a window for Computer Use

Search with `find {"query":"Slack"}`. Use the window ID and desktop from the selected match in `ensure_visible {"id":123,"space":10}`. The CLI equivalent is `ensure-visible --id 123 --space 10`. The desktop restricts the search and is optional unless the ID is ambiguous.

The operation can change the active desktop, column, or tab. It waits for focus and geometry to stabilize. Then it reads the window order again and checks the point through Accessibility.

The result includes `status: ready`, the window ID, desktop, app, bundle, frame, `visibility`, and `visiblePoint` in global macOS points. Partial visibility is sufficient. The point shows only that an area belongs to the window at that instant. The command does not click or guarantee that the app is fully loaded.

Before you interact, identify the intended control.

**CAUTION:** Do not reuse earlier coordinates. The operation can fail after focus changes. If you receive `window_not_visible` or `point_unconfirmed`, check for a panel over the window. Then query the status again.

Clients that need only focus can still use `focus`.

## Agent navigation

The CLI returns JSON with NativeColumns 0.44 or later open and Accessibility permission granted. A global query does not activate windows or switch desktops.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" overview
"$ncwm" overview --space 10
"$ncwm" find Slack
"$ncwm" focus Slack
"$ncwm" focus --space 10 --column 3 --tab 1
"$ncwm" navigate next-tab
"$ncwm" wait --settled --timeout 4
```

### Find windows

`overview` returns Mission Control desktops, their columns, and detected windows. `source` distinguishes the active desktop (`live`), a saved layout (`snapshot`), and a desktop without a saved layout (`configuration`). `focused` indicates the current focus and `lastFocused` the last saved focus. Results can omit hidden apps, minimized windows, and windows with insufficient Accessibility data.

`find TEXTO` matches part of an app name or bundle ID and ignores case. It does not read window titles. It accepts `--space current` or a desktop number. Each result includes the window ID, desktop, and frame in WindowServer points. When available, the result also includes the layout position. Positions start at 1.

`visibility` distinguishes `full`, `partial`, `covered`, `offscreen`, `hiddenTab`, and `inactiveSpace`. For other desktops, also check `tab` and `selected`. The estimate uses window rectangles, even for transparent windows. When NativeColumns is idle and the area is clear, `visiblePoint` identifies a point inside the window.

**CAUTION:** Use focus actions where possible. A click at `visiblePoint` is not necessarily safe. Before you interact, check the window contents.

### Focus windows and switch desktops

`focus NOMBRE` requires an exact, unique app name or bundle ID. To resolve ambiguity, use `--space N` or `focus --id ID`. NativeColumns checks IDs and window identity before activation.

- To switch desktops, use `focus --space N`.
- To activate the selection in a column on the current desktop, use `focus --column N`.
- For a row or tab layout, add `--row N` or `--tab N` as appropriate.

To switch desktops, enable a numbered shortcut in Mission Control. The shortcut must include a modifier and must not duplicate another desktop shortcut. The CLI sends the shortcut and checks the destination. It supports desktops 1 through 10.

If the destination check fails, query `overview` before you retry. Even if activation fails, the desktop switch can still succeed.

### Navigate and wait for windows to settle

`navigate left|right|up|down|first|last|previous|next-tab|previous-tab` starts from the focused window on the active desktop. Tab navigation wraps around. Arrow navigation stops at the edge.

`focus` and `navigate` wait for windows to settle before they return. You can also use `wait --settled` after shortcuts. It checks that NativeColumns is idle and that focus and physical window frames remain stable for at least 120 ms. It compares managed window positions with their targets, including edges outside the screen. The timeout is 1 to 30 seconds, with a default of 4 seconds.

If an agent receives `settle_timeout`, it must query the status again. Stable windows do not guarantee that their content is fully loaded.

## Automatic passkey capture in Ardia

With NativeColumns open, run `"$ncwm" zorder auto show` to see the last three captures in memory. Detection is on by default. `zorder auto clear` cancels the capture and clears the history. `zorder auto off` also disables detection until you use `zorder auto on`. Only the detection setting persists across restarts. A restart clears the reports.

`enabled` shows the detection setting. `observing` indicates whether an observer is connected to detect new Ardia windows. NativeColumns also checks windows during normal classification. You do not need to start a manual capture or keep Terminal open.

- `trigger=classification` means that the window matched the passkey rule.
- `trigger=size` indicates a geometry match at Ardia startup or activation, even on desktops in floating mode.

Neither signal proves the identity of the extension. A change in window dimensions can prevent detection.

Each report includes up to 64 NativeColumns events related to Ardia from the three seconds before detection. Observation continues for up to 15 seconds after detection. A new panel ends the previous capture. NativeColumns does not reconstruct the window order before detection.

- `manager` contains up to 256 events, including earlier context.
- `dropped` counts excess events during capture. `errors` counts failed polls.
- All times use the same monotonic clock. If `end` is absent, the capture is still in progress.

NativeColumns compares changes in window presence, order, and focus. It does not store titles, URLs, window contents, or keystrokes. It queries Accessibility directly for focus. If NativeColumns cannot identify the active app, it omits `active` and reports `focus=unavailable`.
