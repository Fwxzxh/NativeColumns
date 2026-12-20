# Roadmap

Our priority is predictable focus and layout changes in native macOS Spaces. The [changelog](../CHANGELOG.md) lists what shipped. Unchecked items are proposals.

## Stability and usability

- [x] Verify focus and window placement across apps after closing, minimizing, hiding, and restoring windows.
- [x] Test rapid Space and focus changes in Mission Control in addition to engine simulations.
- [ ] Test the shortcuts for sending windows to the previous and next Spaces with a physical keyboard. Panel and CLI transfers worked on macOS 27.3.
- [ ] Verify the current Bitwarden rule the next time Ardia requests a passkey.
- [ ] Test rules on macOS with standard and auxiliary windows from the same app, title changes, and manual overrides.

## Tabs within columns

- [ ] Test ⌘Tab, the Dock, Mission Control, and Space changes with multiple tabbed columns in real apps.
- [ ] Evaluate Ghostty transparency over another window without minimizing that window or hiding its app.
- [ ] Test minimum heights after changes to display resolution and Dock size.

## Reliability

- [ ] Test window closures, minimization, hidden windows, and rapid Space changes with a detached window. Verify that all windows remain accessible.
- [ ] Remove entries for terminated processes automatically. Keep references to hidden windows and windows on other Spaces.
- [ ] Test minimum sizes and stacked windows with extreme margins. Warn the user if an app rejects its new size.
- [ ] Detect save failures. Show the cause and a recovery option in the panel.
- [ ] Compare latency and CPU usage in long focus-switching sessions with previous profiles.

## Installation and maintenance

- [x] Verify [stable signing per Mac](SIGNING.md) and Accessibility access across two different builds.
- [x] Automate builds and tests on macOS with GitHub Actions.
- [ ] Add integration tests with test windows and reproducible screenshots of all seven sections.
- [ ] Choose a license and review attribution before a public release.

## Features to evaluate

- [ ] Define how NativeColumns handles connection and removal of a second display.
- [x] Support custom shortcuts and show individual conflicts.
- [x] Expose appearance and motion settings through the CLI and the agent skill.
- [ ] Evaluate layout recovery after apps reopen without confusing different documents.
