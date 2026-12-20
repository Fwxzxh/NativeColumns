# Navigation in NativeColumns 0.12

The December 15, 2026 test used Ardia and two Ghostty windows. The user alternated between ⌥← and ⌥→ and reported that navigation felt as expected. The animation style and shortcuts stayed the same.

| Metric | Samples | Median | 95th percentile | Initial median | Final median |
|---|---:|---:|---:|---:|---:|
| Event wait time | 63 | 0.11 ms | 0.21 ms | 0.10 ms | 0.12 ms |
| Shortcut processing | 63 | 21.99 ms | 43.10 ms | 17.52 ms | 29.42 ms |
| First position write | 52 | 24.98 ms | 51.19 ms | 22.20 ms | 32.35 ms |
| Transition completion | 31 | 247.77 ms | 296.76 ms | 244.43 ms | 250.86 ms |

NativeColumns reused the cache 51 times and performed 12 full inspections. It recognized 61 focus confirmations and recorded 22 redirects or cancellations. It skipped 498 intermediate updates because the frame budget ran out. The test did not measure pixel presentation or count the frames that reached the display.

The input queue stayed short, but the median time to the first write increased in the second half. The metrics combine different paths and destinations. Version 0.11 did not record these timings, so the [previous profile](navigation-profile-0.11.md) cannot establish a percentage improvement in latency.

To repeat the test, use the same Space, apps, and animation style. Start a new NativeColumns session to reset the counters. After the last arrow keypress, wait two seconds. Read the summary in the [motion guide](motion.md#navigation-performance).
