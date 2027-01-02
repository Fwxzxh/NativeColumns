# Motion and performance

[NativeColumns](../README.md) · [User guide](usage.md) · [Technical guide](DEVELOPMENT.md)

Run the scripts from the repository root. Before you test motion changes, save the [current settings](automation.md#live-settings-and-shortcuts).

## Navigation performance

When an arrow key moves columns from Mail to another app, Mail keeps keyboard focus until the move ends. Mail can then respond to position requests before it updates its controls after focus loss. The next arrow key uses the pending destination as its reference. A click cancels pending activation. With Instant or Reduce Motion, focus changes immediately.

For ⌥← and ⌥→, NativeColumns keeps Accessibility references and row layouts for up to 16 Spaces. After 1.5 seconds or on return to a Space, the inventory needs validation. Pressing Option or entering the Space starts a background WindowServer read. The manager discards stale results and checks current frames, process identity and Space membership before moving windows. If the shortcut arrives first, it checks the inventory synchronously. A mismatch triggers a full scan. Display and permission changes clear all entries.

While a tiled Space settles, the manager keeps the first left or right shortcut for up to 500 ms. It replays the shortcut only if the same transition completes with focus on a managed window. A click or a further Space change cancels the request.

Each horizontal arrow immediately redirects the active slide from its current position. Repeated presses do not wait for earlier animations to finish. The same display link stays active and requests the screen’s maximum refresh rate on displays above 60 Hz. macOS determines the actual rate. If an intermediate frame is late, the animation can skip it.

After 1.2 seconds without horizontal arrow input, the app replaces the local summary in `~/Library/Caches/NativeColumns-navigation.json`. It sends no data and stores no titles, window IDs, or key sequences. Times in milliseconds summarize the last 256 samples of each type from the current process. Counters accumulate from app launch.

- `queueMs` estimates the wait before the handler processes the event.
- `handlerMs` measures synchronous shortcut work, including arrow presses that reach either end.
- `firstPositionWriteMs` measures the interval from the event to the first position write that Accessibility acknowledges. It does not measure physical pixel presentation. Focus changes without window movement produce no sample.
- `finishedMs` covers completed transitions with movement. `retargets` counts redirected transitions.
- `cacheHits` counts cache reuse. `arrowScans` counts full scans. `focusConfirmations` counts focus confirmations. `skippedFrames` counts frames skipped because of overload.

During animated keyboard navigation, NativeColumns starts the slide before activating the destination. Application activation and Accessibility focus writes run on a separate serial queue. The `focusActivate` metric measures the activation call. A new destination cancels pending writes. An already running system call can still finish. Mail retains its end-of-slide handoff.

The slide checks the active Space every frame. It reuses successful membership and process checks for up to 33 ms per window, invalidates them on window changes and redirection, and checks again before a final move. For asynchronous focus, `focusApply` measures elapsed time including waits and can overlap motion. The shortcut handler does not wait for those writes.

## Motion telemetry

With NativeColumns open, read the animation history as JSON.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" telemetry show
"$ncwm" telemetry frames
"$ncwm" telemetry reset
"$ncwm" telemetry sample --seconds 6
```

The new history stays local and exists only in memory. It retains the last 256 display link cycles. For each position or size write, it records times, the result, and the app ID. It excludes titles, content, coordinates, keystrokes, and window IDs. An app restart clears the history.

### Summary and frames

`show` summarizes the 256-cycle window. It measures only geometry writes during animation.

- `apps` groups Accessibility calls by app ID.
- `writeMs` includes the median, 95th percentile, maximum, and count.
- `totalMs` sums the duration of those calls.
- `failures` counts write errors.

`frames` returns cycles in order. Each cycle includes its transition number and writes in the planned order.

- `workMs` measures geometry preparation and submission through the last write, before the focus change.
- `intervalMs` is the expected display interval.
- `sincePreviousMs` measures the time between cycles in the same transition.
- `skipped` counts cycles that the engine skipped.
- `late` counts cycles that the engine processed but finished after the deadline. `lateMs` gives the delay.
- `missedEstimate` uses target times to estimate how many intervals had no display link callback. Adaptive refresh can affect this estimate.

None of these figures directly measures the frames that the monitor shows.

`reset` clears the history in memory. The navigation summary on disk has independent counters.

### Window gaps and overlaps

**Caution:** Sampling adds system load while active. It can detect partial writes before macOS shows the image.

Before you navigate, start `sample`.

`sample` measures horizontal gaps between windows in adjacent columns for 1–30 seconds (5 by default). The CLI queries WindowServer from a separate process and pauses 8 ms between queries. It uses the window selected in each column at the start. It records changes only while more than 5 pt of each window is visible. Indices start at 1.

- `gapPt` measures the gap.
- `absoluteErrorPt` measures the deviation from the inner margin.
- `overlaps` counts samples with a negative gap.
- `overlapDepthPt` measures the overlap in points at each poll that detects an overlap.
- `overlapDurationMs` measures each episode from the first negative sample. It ends at the next sample without overlap, loss of visibility, or the end of sampling. Precision depends on the polling rate.

A count of zero means that there were no usable samples.

## Experimental parallel motion

Select the write mode in Settings → Appearance → Motion. With the app open, you can also read or change the mode from the CLI.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" motion show
"$ncwm" motion parallel
"$ncwm" motion adaptive
"$ncwm" motion async
"$ncwm" motion serial
```

The initial mode is `serial`. The app saves the setting and applies it to the next move. Updates preserve the previous parallel motion setting.

In `parallel` mode, all columns use the same progress value for position calculations. Each process receives its writes in order. Different processes can work at the same time. Each cycle waits for the slowest process. Window openings, layout changes, and size changes remain serial.

### Adaptive mode

The experimental `adaptive` mode keeps the same destinations. It gives the leading column a head start in the direction of motion. It estimates latency for each process during the transition and delays the start of subsequent writes. The maximum delay is 1.25 ms or 20% of the expected interval, whichever is less. The last cycle adds no delay. `adaptiveFrames` is a subset of `parallelFrames`.

### Asynchronous mode

In experimental `async` mode (since 0.45), the display link sends at most one batch at a time per process. It orders columns by actual frame displacement, including during braking. On a keyboard redirect, healthy columns translating together restart from the same logical frame, even when a window snapshot is a refresh behind. If a process is still busy, the link skips the proposed position and recalculates it on the next cycle. Other apps can advance. The animation waits for the last moves to finish before it ends. An interruption can delay the next frame read until active writes finish.

During multi-window moves, the manager samples the selected motion curve against elapsed time. Native moves from rest blend the system curve with smoothstep to spread acceleration across the slide. Native redirects preserve incoming velocity with a cubic tangent. Native reversals take 12% less time than an equal-distance move from rest. The tangent fades over at most 36% of the move and limits additional travel to 22 points. Each callback advances by at most 1.12 refresh intervals. The distance cap is 1.85 times the average travel per refresh, clamped to 111–320 logical points. A late callback can extend the slide while preserving the braking portion of the curve.

Only processes with pending writes restrict the other windows. A pending reference starts at the last acknowledged position and includes up to 111 points toward the submitted position. Other windows can advance another 111 points beyond that reference. If they have already reached the bound, they wait without reversing. These limits apply before edge projection and reserve one point for rounding.

If a position write returns an AX communication failure, only the affected window enters recovery. The manager checks its observed position before retrying. A second failure reserves the last attempt for the destination. Permanent errors and exhausted retries trigger layout reconciliation after the slide. A slow or recovering window rejoins in bounded steps without holding back the rest of the strip.

During arrow navigation, app activation starts immediately. The manager waits for the position workers to finish before issuing AX main-window, focus and raise requests. A new destination cancels pending focus work. Focus confirmation and routine layout checks also wait for motion to finish.

If an app is slow, the animation can take longer. The limit controls motion commands. It does not guarantee a physical distance on screen. Clicks and Reduce Motion allow an immediate finish.

- `leadLimitedFrames` counts cycles in which the limit restricted progress. `leadLimited` identifies each such cycle.
- `asyncFrames` counts asynchronous cycles within `parallelFrames`.
- `deferredPositions` counts proposals skipped because a process was busy, even for repeated proposals of the same final destination.
- In asynchronous mode, `workMs` measures work on the main thread. Telemetry counts AX calls at result collection, which can occur in a later cycle. An interruption between cycles can leave writes out of the history.

### Compare modes

Before each run, reset telemetry. Use `workMs` to measure the combined cost. Also compare the time to `settled`, gaps, and overlaps.

`parallelFrames` counts parallel cycles, including skipped cycles. In `telemetry frames`, `parallel` identifies the cycle strategy even for a single window in motion. Durations for different apps can overlap.

## Window order

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" zorder show --app Ardia
"$ncwm" zorder watch --bundle com.ardia.browser --seconds 60
```

For a single reading, use `show`. Before you reproduce the problem, start `watch`.

`watch` accepts 1 to 300 seconds (60 by default) and returns one JSON document at the end. It works with the manager open or closed. If the manager is open, it must be version 0.47 or later. Each manager supports only one capture at a time. If the CLI stops early, the capture expires automatically after the requested duration.

The capture stays in memory. The CLI writes the report to stdout. The report excludes titles, URLs, content, and keystrokes.

### Observations and manager events

- `observations` includes the initial state and changes to the active desktop, focus, and app windows.
- `order.windows` lists windows in WindowServer order, front to back.
- `appeared` and `disappeared` track changes in on-screen presence, including desktop switches. The first sample includes all windows present.
- `coveredBy` identifies the first window of the same app whose rectangle contains the observed window rectangle. This can include transparent areas.
- `passkeySize` indicates only that the dimensions match a possible Bitwarden panel in Ardia.

If the manager has `classify` events, compare the window ID with those events.

`manager.events` records classification changes and NativeColumns calls to `activate`, `AXMain`, `AXFocusedWindow`, and `AXRaise`. It includes the reason, window, and result for each request. `time` and `end` use seconds on the same monotonic clock as the observations.

**Caution:** The capture pauses 25 ms between queries and can miss brief changes. Focus and order reads are not atomic. The log does not identify calls from other processes. Coincidence in time does not prove causation.

### Capture completeness

Check `manager.status` and the `dropped` counters. Each series retains up to 1024 entries.

| Status | Meaning |
| --- | --- |
| `complete` | The CLI retrieved the log. |
| `absent` | The CLI detected no manager at either the start or the end. |
| `lost` or `changed` | The comparison is incomplete. |

To investigate a login, compare the time the panel appeared with the first change in window order. Also compare that time with manager requests before any manual navigation.
