# Agent diagnostics

The CLI writes a JSON object with `schema: 1` and `ok` to stdout. Read macOS messages on stderr separately.

| Exit code | Meaning |
| --- | --- |
| 0 | Success |
| 1 | An operation or test failed |
| 2 | Invalid syntax or target |

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" --debug help
"$ncwm" --debug status
"$ncwm" --debug windows
"$ncwm" --debug watch 15
"$ncwm" --debug performance 10
"$ncwm" --debug test layout
```

## What to check

**Status.** `managerPID` identifies the open app. `cliAccessibility` describes only the process that the agent started. `moveAPIAvailable` checks whether the SkyLight methods are available. `reservedSendKeys` lists destinations whose shortcuts match system reservations.

**Windows.** `windows` returns frames in points for visible layer-zero windows that WindowServer lists. These include floating windows. WindowServer can reuse IDs. The output excludes titles, documents, screenshots, and keystrokes. The frontmost app can have multiple windows.

`focus` returns one of these values:

- A window ID for the focused window.
- `null`: No window has focus.
- `"unavailable"`: The query failed.

**Monitoring.** Before you reproduce the problem, start `watch N`. It keeps observations in memory. At the end, it returns the first observation and subsequent changes with `elapsedMs`. It waits 100 ms between queries and can miss short transitions. A value of `unavailable` indicates an incomplete sample.

**Performance.** Both `watch` and `performance` accept whole seconds from 1 to 120. `performance N` measures the manager process for N seconds. It samples resident memory every 200 ms and reports the highest observed value. It also reports average CPU use, where 100% equals one core.

Without a duration, `performance` reads only the saved navigation summary. The cumulative `navigation` field can be null or contain data from before launch.

1. After the last shortcut, wait two seconds.
2. Check `savedAt` and `savedSinceLaunch`.
3. Use the [local profile](navigation-profile-0.34.md) to interpret times and samples.

**Restoration.** `test layout` hides two of three simulated windows and restores them after 60 simulated seconds. It checks the final order in all four combinations. The test does not affect the desktop or require Accessibility access.

## Navigation timing

If the manager saved data with this version, `--debug performance` includes `navigation.stagesMs`. Each stage retains up to 256 samples. `count` gives the number of samples in the summary. Times are in milliseconds.

- `drain`: Wait for pending writes before the geometry read.
- `cacheRefresh` and `scan`: An update from WindowServer and a full scan, respectively. A failed update can produce both samples.
- `focusRead` and `focusApply`: A focus query and an immediate focus change, respectively. `focusApply` excludes deferred transfers.
- `focusMain`, `focusWrite`, and `focusRaise`: AX operations within `focusApply`.
- `menuUpdate`: The initial indicator update during an arrow-key move.
- `tabPreparation`: Preparation of tab groups without title queries.
- `tabTitleRead`: A single title read for a visible tab bar. This can occur without an arrow keypress. The manager does not store title text in diagnostics.

Except for `tabTitleRead`, these stages apply to the left and right arrow shortcuts. Not every keypress runs every stage.

**Caution:** Do not add stage percentiles to estimate total latency or the time until motion appears on screen.

### Display and menu bar cadence

To measure callbacks without window movement, use one monitor. The first command compiles a standalone probe. The second compares one display link with two at the default and maximum refresh rates.

```sh
swiftc -swift-version 6 -O Scripts/benchmark-display-link.swift -o .build/display-link
.build/display-link
```

The probe accepts an optional JSON file from `telemetry frames`. It reads only `intervalMs` and `sincePreviousMs`. The effective rate is 1000 divided by the mean interval in milliseconds. The probe does not measure pixel presentation.

To isolate the focus indicator, disable Reduce Motion. Then run this test:

```sh
NC_MENU_CADENCE=1 swift test -c release --filter measureMenuCadence
```

A temporary icon appears in the menu bar. The test does not register shortcuts or move windows. It alternates four variants over 12 rounds. Each transition lasts approximately 250 ms. The reference display link measures intervals between callbacks within each transition.

- `unchanged` leaves the initial icon unchanged.
- `once` assigns the final image once.
- `imageOnly` runs `MenuFocus` without intermediate images on the button.
- `animated` shows the full animation on a real button.

To isolate the effect of button updates, compare `imageOnly` with `animated`.

The isolated test retains the previous animation. It does not reproduce the AX writes from the manager. `menuTick` measures synchronous work in the callback. `menuImage` measures image creation. `menuAssign` measures image assignment to the button. AppKit can draw the image later.

### Field test: Focus indicator cadence

The manager animates the focus and viewport layers over a reusable template and restores the native image after scrolling settles. The table shows four variants from the previous experiment. The 30 and 60 Hz limits applied only to the icon. The manager no longer supports these variants.

**Local baseline:** Release, macOS 27.2.1, 2560 × 1440 at 165 Hz, `spring`, speed 1, `async` mode.

1. Use the six-window layout from the first movement protocol.
2. After one arrow keypress to check navigation, start each variant from the third column.
3. Before each run, run `telemetry reset`.
4. Once per run, hold Option and press `→ → ← ← ← ← → →`.
5. Check that six moves occur and focus returns to the original window.

For the first two runs, use 450 ms pauses. Combine the `sincePreviousMs` intervals from `telemetry frames` for both runs. Exclude missing values between transitions.

For the third run, use 550 ms pauses. Separately, sample the horizontal position of the same third-column window in WindowServer approximately every 3 ms.

| Indicator | Callbacks/s | P95 interval (ms) | Median position changes per move | Median position interval (ms) |
| --- | ---: | ---: | ---: | ---: |
| `normal` | 78.14 | 15.30 | 13 | 12.17 |
| `instant` | 162.57 | 6.11 | 21.5 | 6.13 |
| `fps60` | 99.95 | 15.69 | 13.5 | 12.12 |
| `fps30` | 128.55 | 13.84 | 17 | 8.69 |

Geometry polling can miss changes. No column measures the pixel presentation rate.

**Caution:** Do not apply these figures to other apps without a new test.

### First movement

`navigation.firstFrameMs` separates starts from rest (`idle`) from target changes on the same `CADisplayLink` (`retarget`). Each group retains up to 256 moves. After the first successful position write, the manager records all five intervals together.

| Field | Interval in ms |
| --- | --- |
| `eventToReady` | Keyboard event → animation ready with a new or reused display link |
| `readyToHandlerEnd` | Animation ready → end of shortcut handler |
| `handlerEndToTick` | End of handler → start of first motion calculation |
| `tickToWrite` | Start of first calculation → end of first successful position write |
| `eventToWrite` | Keyboard event → end of that write |

In the baselines, the first calculation starts in the display callback. The experiment starts the calculation at the end of the shortcut handler, before the callback. `navigation.immediateStarts` counts early starts that recorded a write. This cumulative counter does not measure the refresh rate.

In asynchronous mode, the timestamp marks worker completion, not result collection. A write does not measure pixel presentation. The wait for the callback includes other work on the main thread. The metric excludes instant moves, focus changes without movement, and transitions without a completed first write.

For total time and version comparisons, use `eventToWrite`. Do not add medians or P95 values.

#### Baseline protocol (0.64, Release, macOS 27.2.1, 2560 × 1440)

Use an empty desktop. Create six AppKit windows in one process. Group the first two as tabs. Use five half-screen columns with 16-point inner gaps and 12-point side margins. Select `spring`, `async`, and speed `1.0`.

**Note:** Navigation telemetry is cumulative. `telemetry reset` does not clear it. The pauses are Cua delay settings, not exact intervals between events.

1. For each run, start the manager without previous samples.
2. Focus the second column. Press Option + Right Arrow once. Check that the third column has focus. Wait two seconds.
3. Hold Option and repeat `→ → ← ← ← ← → →` six times. For the normal run, pause 450 ms between keypresses. For the burst run, pause 95 ms.
4. Wait at least two seconds. Check that the third column has focus and the original scroll offset is restored.
5. Capture the result with the installed manager binary. Use a new file for each run.

```sh
python3 Scripts/first-frame.py capture "$ncwm" .build/normal.json --arrows 49
python3 Scripts/first-frame.py report docs/baselines/first-frame-normal.json .build/normal.json
```

After the restart and the burst run:

```sh
python3 Scripts/first-frame.py capture "$ncwm" .build/burst.json --arrows 49
python3 Scripts/first-frame.py report docs/baselines/first-frame-burst.json .build/burst.json
```

The script only reads diagnostics and saves summaries. It does not generate keystrokes. `capture` checks `savedSinceLaunch` and the requested count. `report` shows differences in ms (candidate minus baseline). The baseline files contain one run per pace, each with 49 focus confirmations.

Compare only runs that use the same protocol.

| Baseline | Samples | Median `eventToWrite` | P95 |
| --- | ---: | ---: | ---: |
| Normal, from rest | 36 | 60.61 ms | 73.46 ms |
| Burst, new target | 47 | 15.45 ms | 24.76 ms |

**Caution:** Do not compare new bursts with historical `retarget` times. The historical burst included one start from rest and 47 target changes. Now each move ends before the manager processes the next queued arrow. `eventToWrite` includes the queue delay.

### Bridge frame

To compare starts from rest against a baseline without a bridge, use `docs/baselines/immediate-normal.json` in `report`. The `docs/baselines/immediate-burst.json` baseline covers the previous continuous navigation behavior.

The manager schedules one extra attempt after one display interval. The first real callback, a new target, or motion cancellation cancels the attempt. If a process still has a write pending, the manager skips that process and submits positions to the others. The bridge uses the same curve and does not restart the clock.

- `navigation.bridgeSubmissions` counts bridge frames that submitted at least one position task. It does not establish that the display showed the frame.
- `navigation.bridgeBusy` counts attempts that found at least one process with pending work. Other processes may still receive updates during that attempt.

Both counters are cumulative. They exclude attempts canceled before they ran. `eventToWrite` measures only the start.

To measure continuity, compare the intervals between the first three position changes of the same window.

## Move between desktops

For a visual test, select an existing desktop other than the current one in `status`. The number matches the Mission Control order.

**Caution:** Keep the pointer free. On macOS 27, the manager opens Mission Control and drags the window thumbnail. If the active desktop changes, the result is invalid.

On macOS 27, run the CLI from the same bundle as the open manager.

```sh
"$ncwm" --debug test move 3
```

The test opens a temporary window without activation. On macOS 27, the manager first checks that the window belongs to another process of the same executable. The CLI waits up to five seconds and requires eight consecutive readings at the destination. On earlier versions, the test uses SkyLight with two readings and a three-second limit.

The window closes at the end. The test does not change settings or accept an external window ID.

- `requested` means that the test sent the request. Only `confirmed` proves arrival.
- `observed` lists the regular desktops that the last query detected.
- `route` distinguishes `missionControl` from `bridge`.

See the [macOS 27.3 validation](space-transfer-0.34.md).

To compare the test with the panel or actual shortcut, run `--debug status` after the attempt.

`lastManagerMove` describes the last move request from the manager in this session. It includes Unix time in seconds, PID, source, destination, result, and check count. Without valid data, the field is null. The manager replaces a single cache file, `~/Library/Caches/NativeColumns-last-move.json`. The independent CLI test does not replace this record.

## Development checks

1. Run `swift test`.
2. [Package the app](SIGNING.md).
3. With the manager open, check the interface with `python3 Scripts/check-diagnostics.py .build/NativeColumns.app/Contents/MacOS/NativeColumns`.

The script does not move windows between desktops or change desktops.
