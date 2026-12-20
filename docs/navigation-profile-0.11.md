# Focus switching in NativeColumns 0.11

On December 15, 2026, a local test used Ardia and two Ghostty terminals in one Space. The user noticed a delay during repeated switches between ⌥← and ⌥→.

The profiler sampled the process for 35 seconds at a requested interval of 5 ms. The test included idle time. Samples show where the thread spent time, including waits. They do not count calls or dropped frames.

## Results

Across both call paths, 317 main-thread samples fell inside `ScrollAnimation.tick`.

| Operation | Samples |
|---|---:|
| Set the window position through Accessibility | 173 |
| Verify the window Space and app state | 109 |
| Read the active Space | 33 |
| Other code in the method | 2 |

The call stacks for position writes show waits in `mach_msg`. On each arrow keypress, `Manager.run` also inspects windows on the main thread. Focus notifications can trigger another inspection.

CPU usage reached 14.5% in `ps` readings. Resident memory stabilized near 63 MiB during the test. A later reading showed 0% CPU usage. This interval cannot rule out long-term memory problems.

A separate read-only test used the same three windows. After 20 warm-up iterations, the test alternated the order of the two strategies for 200 iterations. Three separate Space membership queries took a median of 62.1 µs. A single batch query took 20.8 µs.

The batch query returned the same result with a nonexistent ID added. It cannot validate each window on its own. These timings cover only that query outside the stress test.

## Hypothesis and next steps

The main thread handles input, window inspection, and animation. Synchronous waits for other apps can delay arrow key handling. The profile does not measure keypress-to-screen latency or prove that a queue grows.

1. Record navigation event receipt, first movement, and transition completion times without recording content. Compare medians and 95th percentiles at the start and end of the test.
2. Try reusing Accessibility elements between keypresses. Refresh frames and invalidate the cache on changes to windows, permissions, the display, or the Space. If a notification only confirms the requested focus, skip the extra inspection.
3. If the next frame is ready, skip obsolete intermediate positions. Preserve each navigation command and the final destination. Verify that no window moves in another Space.
4. Compare instant and native animations to separate focus costs from animation costs. During movement, also test a direction change, a terminal closure, and a Space change.
