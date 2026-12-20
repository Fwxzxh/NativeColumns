import AppKit
import Columns
import SpaceBridge

@MainActor
final class WindowTransfer {
    enum Outcome: String {
        case requestRejected, appExited, destinationUnconfirmed, confirmed
    }

    private let retry: DeferredWork

    init(retry: DeferredWork = DeferredWork()) {
        self.retry = retry
    }

    // Acceptance is synchronous for the CLI. Only the destination check confirms arrival.
    func request(_ record: SavedWindow, app: NSRunningApplication, from source: Desktop,
                 to destination: SpaceInfo, completion: @escaping (Outcome) -> Void) -> Bool {
        let target = Desktop(id: destination.id, area: source.area)
        func finish(_ outcome: Outcome, checks: Int, route: String) {
            Diagnostics.recordMove(source: source, destination: destination, outcome: outcome.rawValue,
                                   checks: checks, route: route)
            completion(outcome)
        }
        func verify(route: String) {
            confirm(terminated: { app.isTerminated }, arrived: { target.contains(record.id) }) {
                finish($0, checks: $1, route: route)
            }
        }

        // Mission Control requires the focused window on the active desktop.
        if #available(macOS 27, *), Desktop.currentID() == source.id, Window.focusedID() == record.id {
            let transfer = MissionTransfer(window: record.id, owner: record.pid, source: source,
                                           destination: destination, spaces: SpaceInfo.list())
            Task { @MainActor in verify(route: await transfer.perform()) }
        } else {
            guard NCRequestMove(record.id, destination.id) else {
                finish(.requestRejected, checks: 0, route: "bridge")
                return false
            }
            verify(route: "bridge")
        }
        return true
    }

    func confirm(terminated: @escaping () -> Bool, arrived: @escaping () -> Bool,
                 completion: @escaping (Outcome, Int) -> Void) {
        func check(_ previous: Int) {
            guard !terminated() else { completion(.appExited, previous); return }
            if arrived() {
                completion(.confirmed, previous + 1)
            } else if previous == 12 {
                completion(.destinationUnconfirmed, previous + 1)
            } else {
                retry.schedule(after: .milliseconds(80)) { check(previous + 1) }
            }
        }
        check(0)
    }
}
