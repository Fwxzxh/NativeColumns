# NativeColumns Changelog

## 0.64 · 2026-12-19

- The menu bar thumbnail animates changes in focus and tab selection. During rapid changes, each animation continues from the current position on screen.
- The bottom indicator tracks window movement. You can adjust the timing and curve at runtime with `focusMS`, `viewportMS`, and `focusCurve`.

## 0.63 · 2026-12-19

- GitHub Actions runs the Swift and CLI tests on macOS, builds in Release mode, and checks the ad hoc signed package. It keeps the test ZIP for seven days.
- Local packaging still uses the stable signature and the usual path.

## 0.62 · 2026-12-19

- If macOS reports no valid focus yet when the selected tab closes, NativeColumns keeps the adjacent tab selected. NativeColumns ignores actions from outdated panels and requests to restore focus from earlier desktop switches.
- When a process exits, NativeColumns uses its PID and start time to remove its floating window exceptions.

## 0.61 · 2026-12-19

- You can edit all 32 app shortcuts in Settings, through the CLI, or through MCP. NativeColumns checks for conflicts before it releases the previous key combination.

## 0.60 · 2026-12-19

- You can change appearance and animation settings at runtime through the CLI and MCP. NativeColumns checks the settings as a group and saves them. Both interfaces support read-only queries.

## 0.59.17 · 2026-12-19

- The thumbnail animation starts after a delay of 140 ms instead of 160 ms. The curves and the rotation of the number stay the same.

## 0.59.16 · 2026-12-19

- The delay between the expected desktop arrival and the start of the thumbnail animation decreases from 220 to 160 ms. The curve and the rotation of the number stay the same.

## 0.59.15 · 2026-12-19

- The thumbnail calculates the bottom bar before the slide starts. The slide starts faster and spends more time on deceleration. The rotation of the number stays the same.

## 0.59.14 · 2026-12-19

- The thumbnail slides across its full width in 340 ms. The previous desktop exits on the opposite side. The number still rotates independently.

## 0.59.13 · 2026-12-19

- The thumbnail waits an extra 60 ms. The number rotates within its own area, upward for forward navigation and downward for backward navigation.

## 0.59.12 · 2026-12-19

- The menu bar indicator waits for the desktop switch signal before it decelerates. The number changes at the end of the slide.

## 0.59.11 · 2026-12-19

- When Mission Control resumes live updates, the menu bar indicator briefly decelerates. The number and columns move together inside the native indicator.

## 0.59.10 · 2026-12-19

- The number and thumbnail decelerate together until 60 ms after the expected desktop arrival. The slide distance depends on the available width and reaches 24 pt.

## 0.59.9 · 2026-12-19

- For numbered shortcuts, the menu bar indicator times its deceleration to the expected end of the Mission Control transition. For gestures, it updates the confirmed destination without a second slide.

## 0.59.8 · 2026-12-19

- Once macOS reports the desktop switch, the indicator shows only the final 180 ms of deceleration. It animates a single thumbnail of the destination and keeps the same width.

## 0.59.7 · 2026-12-19

- The menu bar indicator starts the slide once macOS reports the active desktop. NativeColumns no longer listens for shortcuts or waits 120 ms. The width stays fixed. At normal speed, the native style still takes 300 ms.

## 0.59.6 · 2026-12-19

- The menu bar indicator starts the slide 120 ms after it anticipates a switch from a numbered shortcut. Gestures and changes of direction during a slide still take effect immediately.

## 0.59.5 · 2026-12-19

- The menu bar indicator keeps a fixed width during desktop switches. It anticipates switches from numbered Mission Control shortcuts where available. It checks the active desktop to correct the indicator after a canceled switch.

## 0.59.4 · 2026-12-19

- At normal speed, the horizontal slide of the menu bar indicator takes 300 ms in the native style. The indicator gets the desktop ID and number in one WindowServer query.

## 0.59.3 · 2026-12-19

- The menu bar indicator moves from the first frames. If the same desktop changes its layout during the slide, the button keeps its width and the thumbnail continues to move. The button shows the latest state at the end of the slide.

## 0.59.2 · 2026-12-19

- The menu bar indicator uses the direct slide from variant B in the animation lab. The number and thumbnail move horizontally together at a constant size and opacity. Variant A remains available in the lab.

## 0.59.1 · 2026-12-19

- The number travels a shorter distance in 390 ms. It starts gently and decelerates gradually. The animation bounds follow the macOS text rectangle to keep the edge of the last column visible.

## 0.59 · 2026-12-19

- The desktop number moves vertically and the thumbnail moves horizontally. When you reverse direction, each continues from its current position.
- General → Menu Bar includes an animation lab. You can compare two animations on simulated desktops, adjust the timing, and try rapid switches.

## 0.58.7 · 2026-12-19

- Animated thumbnails keep the same orientation as the button at rest. The bar that marks the visible part of the desktop stays below the columns throughout the transition.

## 0.58.6 · 2026-12-19

- The menu bar reserves the button width but does not draw the destination thumbnail or number beneath the animation. Both reappear at the end of the slide.

## 0.58.5 · 2026-12-19

- When you switch desktops, the old thumbnail shrinks and fades as the new one slides in and gently decelerates. If you switch again during the slide, the animation continues from the current positions on screen.
- At normal speed, the native style still takes 350 ms. The animation still starts in sync with the desktop switch.

## 0.58.4 · 2026-12-19

- The menu bar thumbnail shows the position, order, and focus of floating windows. A dotted outline identifies empty desktops.
- The slide starts as soon as the menu bar detects a desktop switch. At normal speed, it takes 350 ms in the native style and 380 ms in the smooth style.

## 0.58.3 · 2026-12-19

- The menu bar starts the slide as soon as it detects the destination desktop, before the window scan finishes. It can briefly show the last saved thumbnail until the live layout arrives.

## 0.58.2 · 2026-12-19

- When you switch to a desktop in floating mode, the symbol keeps the width of the previous diagram. It accelerates and decelerates smoothly.

- The indicator transition starts earlier and takes the same time even for diagrams of different widths. The debug build includes a temporary preview with `--preview-menu`.

## 0.58.1 · 2026-12-19

- The menu bar again uses the native Core Animation transition. The thumbnail and number slide together in the same direction as Mission Control.

## 0.58 · 2026-12-19

- The menu bar thumbnail slides in Mission Control order. Changes to focus or layout during a switch update the destination without interruption to the animation.

## 0.57 · 2026-12-19

- A window search test compares WindowServer, Accessibility, and MCP. It compares IDs, latency, queries, and response sizes.
- The focus border sits directly above its window so that PiP videos and dialogs on top can cover it.

## 0.56 · 2026-12-18

- Optional CLI and MCP sessions restore the original desktop, window, and tab at the end of a task. Before navigation continues, NativeColumns checks for focus changes and input activity.

## 0.55 · 2026-12-18

- In the CLI and MCP, `context` summarizes the current desktop and searches for several apps in one read-only query. The response includes limits and match counts but omits titles and geometry.

## 0.54 · 2026-12-18

- `ensure_visible` in MCP and `ensure-visible` in the CLI use Accessibility to check focus, stability, and a visible point. Both are available in navigation mode.

## 0.53 · 2026-12-18

- NativeColumns integrates with T3 Code. A navigation test uses the MCP SDK.
- Compatible clients receive structured responses. JSON text remains available.

## 0.52 · 2026-12-18

- Integration tests cover the local server, query latency, and navigation through Accessibility.

## 0.51 · 2026-12-18

- The local MCP server uses stdio and provides six tools and a read-only mode.

## 0.50 · 2026-12-18

- Desktops, columns, windows, tabs, and search now have Accessibility identifiers.

## 0.49 · 2026-12-18

- The window navigator supports global search. You can open it with ⌃⌥Space, from the CLI, or from the menu.

## 0.48 · 2026-12-18

- Diagnostics query Accessibility for focus at each sample to track app changes during long captures.
- NativeColumns automatically captures possible Ardia passkey panels in memory. The CLI adds `zorder auto show|clear|on|off`.

## 0.47 · 2026-12-18

- `zorder show` and `zorder watch` let you compare window order in an app with focus and NativeColumns actions. Neither command saves titles or content.

## 0.46 · 2026-12-17

- Asynchronous movement stays within 112 logical points ahead of confirmed positions. Telemetry counts cycles that reach this limit in `leadLimitedFrames`.

## 0.45 · 2026-12-17

- You can select experimental asynchronous mode for horizontal movement in Appearance or with `motion async`. Each process moves at its own pace without a backlog of intermediate positions.
- Telemetry tracks asynchronous cycles and counts proposals that NativeColumns skips because a process is busy.

## 0.44 · 2026-12-17

- You can focus a window by app, ID, column, row, or tab. NativeColumns supports relative navigation and desktop switches through enabled Mission Control shortcuts.
- `wait --settled` compares focus and window frames from WindowServer with the state of the window manager.

## 0.43 · 2026-12-17

- `overview` and `find` list desktops, columns, tabs, and windows. The results include visibility estimates and on-screen points inside windows.

## 0.42 · 2026-12-17

- The experimental `adaptive` mode assigns priority by direction and adjusts movement to the latency of each process.
- NativeColumns measures overlap depth and estimates overlap duration.

## 0.41 · 2026-12-17

- An experimental mode moves windows from different processes in parallel during horizontal navigation. You can enable it in Settings or with `motion parallel`. The default mode remains `serial`.
- Telemetry identifies the mode of each cycle and counts parallel cycles.

## 0.40 · 2026-12-17

- Local telemetry tracks animations by app and display cycle. The CLI provides `telemetry show`, `frames`, and `reset` to inspect and reset the history in memory.
- The CLI command `telemetry sample` measures temporary gaps and overlaps between columns.

## 0.39 · 2026-12-17

- During animated navigation from Mail to another app, NativeColumns finishes the column movement before it activates the destination. If the destination is already visible and needs no animation, focus changes immediately.
- Each successive arrow key press starts from the pending selection. A click, a desktop switch, or a new selection cancels the previous activation.

## 0.38 · 2026-12-17

- The CLI lets you focus, detach, or reattach a window by ID. You can also send it to another desktop by ID.
- You can group windows into tabs or rows, separate or swap them, adjust widths, create proportional pairs, and balance the layout. NativeColumns saves edits to inactive desktops until you visit them.
- When you send a background window to another desktop, the other tabs keep their selection.

## 0.37 · 2026-12-17

- `layout show --space N` and `windows list --space N` query another desktop without activation. The output includes the Mission Control number and the layout source. If the last saved focus is still available, the output includes it too.

## 0.36 · 2026-12-17

- The CLI and skill let you identify apps, inspect the live layout, and diagnose the focused window or a window by ID.
- You can create, edit, and remove rules by UUID. NativeColumns checks the rules and reloads the panel. You can use the focused window as the basis for a rule.
- You can record window openings with an app filter, a time limit, and optional titles.

## 0.35 · 2026-12-17

- In the new Rules section, you can create, edit, and remove rules based on the focused window. You can choose floating mode or columns and specify an optional initial width.
- Rules distinguish standard windows, dialogs, and Bitwarden prompts in Ardia. They can also match parts of a title. The panel shows which criterion matched.
- If you minimize or hide several windows in succession, you can restore them individually. Each window regains its original order, width, and tabs.
- On macOS 27, NativeColumns opens Mission Control and drags the window thumbnail to the destination. The pointer moves for a few seconds. NativeColumns updates the saved layout after it checks that the move succeeded.
- The CLI and skill add JSON diagnostics to monitor windows, measure CPU and memory use, and inspect latency. You can also test how NativeColumns restores and moves a temporary window.

## 0.34 · 2026-12-17

- Once Accessibility reports that the app has no windows or focus, focus can return during the closing animation. NativeColumns checks the desktop, destination, and user interaction again before it activates the destination.
- As windows open or close, NativeColumns preserves the direction of movement as it applies column positions.
- If WindowServer still lists a minimized or hidden window, the window can return to its column after 15 seconds. NativeColumns keeps up to 32 temporary references in memory and checks each window’s identity before it reattaches the window.

## 0.33 · 2026-12-16

- In Ardia, NativeColumns keeps Bitwarden passkey prompts in floating mode under two conditions. The prompt must match the panel size. Its title must be compatible or not yet available.

## 0.32 · 2026-12-16

- When a focused window opens on the right, it follows the edge of the column that moves or narrows to make room. The movement uses the selected curve and speed.
- If space is already available, the style is instant, or Reduce Motion is on in macOS, NativeColumns places the window immediately.

## 0.31 · 2026-12-16

- The first window of an app gets priority as soon as it appears. NativeColumns requests Accessibility attributes in a batch. It requests the new window position before it prepares tab titles and icons.

## 0.30 · 2026-12-16

- When the active window closes, focus can return to the previous window while NativeColumns checks the desktop layout.
- For consecutive temporary absences, NativeColumns keeps separate references for 15 seconds to restore window order and width.

## 0.29 · 2026-12-16

- If an app stays active after its last window closes, NativeColumns restores focus. Each desktop keeps a history of recent windows and checks window identity before reuse.
- NativeColumns preserves focus on floating windows and dialogs. A desktop switch or another click cancels a pending request to restore focus.

## 0.28 · 2026-12-16

- From the moment a new app becomes active, NativeColumns monitors its newly focused window. It requests the final position as soon as possible and animates only existing windows.
- Windows that open with focus get a new column next to the previous focus. Other columns keep their groups and relative order.
- If NativeColumns retries a partial read as a window closes on the same desktop, the transition continues.

## 0.27 · 2026-12-16

- When a window opens or closes, the other windows adjust their positions and sizes at the selected speed and in the selected style. The gaps between rows stay the same throughout the transition.
- Once WindowServer reports a closure on the same desktop, the other windows can fill the space without the 0.6 s delay for desktop switches.

## 0.26 · 2026-12-16

- A desktop switch cancels earlier synchronization requests. If known windows are absent, NativeColumns waits for 0.6 s of continuous absence before it rearranges the layout. It applies complete results immediately.
- For 15 s, a temporary copy of each desktop layout can restore the position and width of windows that return with the same identity. The copy excludes windows that you detach manually.

## 0.25 · 2026-12-16

- The control center thumbnail leaves 8 pt between the tabs and their window. The tab strip highlights the selection, and the footer shows the tab position.
- This release adjusts outlines, contrast, and the indicator for the visible part of the layout.

## 0.24 · 2026-12-16

- In Adaptive and Compact modes, the menu bar indicator distinguishes tabbed columns from Fit rows.
- You can select each tab by its icon in the thumbnail. The accessibility description gives the position of the focused tab.

## 0.23 · 2026-12-16

- You can enable experimental tabs for each column with ⌃⌥T or from the menu. The tab bar shows icons and titles to distinguish windows from the same app. It animates selection and supports Reduce Motion.
- You can select a tab with a click or with ⌥↑ / ⌥↓. When you return to rows, NativeColumns restores the proportions. Existing desktops keep their previous mode.

## 0.22 · 2026-12-15

- Margins includes a three-window preview and sliders with 1 pt increments. The preview updates as you drag a slider. The change takes effect on release.
- You can link all four edges without a change to the gaps between windows.

## 0.21 · 2026-12-15

- The adaptive indicator ranges from 24 to 64 pt wide. Its width depends on the proportions of the layout and screen. The panel ranges from 332 to 400 pt wide.
- The indicator slides during desktop switches and fades during layout changes. It respects the selected style, speed, and Reduce Motion setting.

## 0.20 · 2026-12-15

- The variable-width indicator shows up to eight columns. A line marks the visible part of the desktop. Compact mode remains available.
- In tiling mode, the control center is 480 pt wide. The thumbnail preserves measured proportions except where it must maintain a minimum target size for interaction.

## 0.19 · 2026-12-15

- A dynamic icon shows the layout, focus, and a configurable desktop number.
- The control center includes an interactive thumbnail of columns and stacks, a list of floating windows, and quick actions.
- A right-click opens settings. ⌥ + click switches the desktop mode. ⌃⌥, still opens settings.

## 0.18 · 2026-12-15

- As the focus border appears, its opacity, thickness, and color change briefly. Rapid navigation reduces the effect.
- A separate control in Appearance lets you disable the border animation.
- The delay between apps on the same desktop is shorter.

## 0.17 · 2026-12-15

- The adaptive focus border reads all four corners and caches the results by window, process, and size.
- New controls let you select an automatic or manual radius, choose continuous or circular curvature, and adjust the outer gap.
- When a window touches a screen edge, the border stays outside the window on the visible sides.

## 0.16 · 2026-12-15

- You can move the focused window to a regular desktop. NativeColumns checks that the window belongs to that desktop before it updates the cache.
- The new Shortcuts view groups key combinations by function. It includes optional shortcuts to send windows to other desktops and a read-only Mission Control section.
- NativeColumns detects conflicts with reserved shortcuts. You can control each shortcut to send windows separately. NativeColumns skips only the shortcuts already in use.

## 0.15 · 2026-12-15

- ⌥⇧Space saves a reference for each window. If space permits, a return to tiling restores the position between adjacent windows, column width, height ratio, and scroll offset.
- When you detach a window again, it returns to its previous position and size in floating mode.
- The panel includes General, Desktops, Margins, Appearance, Shortcuts, and Permissions. General lets you switch the mode of the focused window. Margins includes a preview.
- Five new tests cover individual window restoration. They include windows that you detach in different orders and IDs that another process reuses.

## 0.14 · Repository baseline

The initial import includes earlier local work. The `v0.14` tag identifies this baseline.

- Native desktops have persistent modes and a status indicator in the menu bar. NativeColumns caches the full desktop layout and restores previous window frames.
- NativeColumns supports scrollable columns, stacks, proportions, full width, and focus. Shortcuts let you group and reorder windows.
- NativeColumns supports interpolation, resumes interrupted animations, and reuses geometry for rapid navigation. The navigation profiles for [0.11](docs/navigation-profile-0.11.md) and [0.12](docs/navigation-profile-0.12.md) remain available.
- NativeColumns supports exclusion rules, minimum sizes, and a focus border. The permissions panel includes a draggable icon.
- NativeColumns provides editable margins, a JSON command interface, and a local skill for agents.
