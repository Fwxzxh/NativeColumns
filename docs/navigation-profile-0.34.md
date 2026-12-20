# Focus changes in NativeColumns 0.34

The local test ran on December 17, 2026, on macOS 27.3. It used a production build from tag v0.34 with a local fix for column order after successive window absences.

## App activation

Three temporary AppKit apps each opened one standard window on Space 1. The test alternated between the two outer apps 60 times at 460 ms intervals. All three windows retained their order and widths of 1,262 points.

Timing began with each activation request. The test queried the active app and the horizontal window position in WindowServer, with an 8 ms pause between queries. All 60 activations reached the target within the 450 ms observation period per attempt.

| Metric | Median | P95 | Median of first 30 | Median of last 30 |
|---|---:|---:|---:|---:|
| App active | 18.3 ms | 25.2 ms | 18.3 ms | 18.2 ms |
| Movement greater than 1 point | 62.3 ms | 76.9 ms | 61.7 ms | 64.6 ms |
| Within 2 points of target | 216.4 ms | 229.7 ms | 216.0 ms | 216.7 ms |

The visible columns before the first focus change determined the target position. Sampling includes the cost of WindowServer queries. It does not measure pixel presentation on the display.

## CPU and memory

Average CPU usage equals the increase in NativeColumns process CPU time divided by elapsed time. A value of 100% represents one core. The test queried `ps` approximately every 450 ms.

| Interval | Average CPU | Peak CPU observed in ps | Peak resident memory |
|---|---:|---:|---:|
| Idle before test, 6 s | 0.62% | 0.8% | 21.3 MiB |
| Launch, activations, and exit, 33.8 s | 13.01% | 19.1% | 44.5 MiB |
| Idle after test, 5 s | 0.59% | 4.0% | 44.3 MiB |

CPU usage returned to baseline. Five seconds of idle time cannot establish long-term memory behavior.

## Comparison with earlier profiles

The [0.11 profile](navigation-profile-0.11.md) recorded peak CPU usage of 14.5% and about 63 MiB of resident memory with Ardia and Ghostty. The apps, cadence, and activation method differed. The difference in peak values does not establish a NativeColumns regression.

The [0.12 profile](navigation-profile-0.12.md) used the internal app clock to measure shortcuts. Before this test, the 0.34 session recorded four shortcuts with a median processing time of 15.57 ms. Across three transitions, the median time to the first write was 24.19 ms. The median completion time was 258.63 ms.

This small sample is separate from the 60 external activations. To compare versions, repeat the same shortcut sequence with the same apps and motion settings.
