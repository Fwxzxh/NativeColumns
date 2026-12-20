import Columns
import Foundation
import Testing
@testable import Preview

@MainActor private final class WatchProbe {
    let record = SavedWindow(space: 4, id: 7, pid: 10, launch: Date(timeIntervalSince1970: 1), frame: .zero)
    var timers: [Timer] = []
    var state = FocusWatch.State.check
    var observation = FocusWatch.Observation.unchanged
    var checks = 0
    var rescans: [UInt32?] = []
    lazy var watch = FocusWatch(schedule: { [unowned self] in timers.append($0) }, observe: { [unowned self] _ in
        checks += 1
        return observation
    })

    func start() {
        watch.watch(record, state: { [unowned self] _ in state }, rescan: { [unowned self] in rescans.append($0) })
    }
}

@MainActor @Test func focusWatchWaitsDuringAnimationAndStopsOnStaleFocus() throws {
    let probe = WatchProbe()
    probe.start()
    let timer = try #require(probe.timers.first)
    #expect(timer.timeInterval == 0.1)
    probe.state = .wait
    timer.fire()
    #expect(timer.isValid && probe.checks == 0)
    probe.state = .check
    timer.fire()
    #expect(probe.checks == 1 && probe.rescans.isEmpty)
    probe.state = .stop
    timer.fire()
    #expect(!timer.isValid && probe.checks == 1)
}

@MainActor @Test func focusWatchReplacesTimerAndStopsForSingleWindow() throws {
    let probe = WatchProbe()
    probe.start()
    let first = try #require(probe.timers.first)
    probe.start()
    let second = try #require(probe.timers.last)
    #expect(!first.isValid && second.isValid)
    probe.watch.watch(nil, state: { _ in .check }, rescan: { _ in Issue.record("Unexpected rescan") })
    #expect(!second.isValid && probe.timers.count == 2)
}

@MainActor @Test func focusWatchReportsFadeUntilWindowDisappears() throws {
    let probe = WatchProbe()
    probe.start()
    let timer = try #require(probe.timers.first)
    probe.observation = .fading
    timer.fire()
    #expect(timer.isValid && probe.rescans == [probe.record.id])
    probe.observation = .gone
    timer.fire()
    #expect(!timer.isValid && probe.rescans == [probe.record.id, nil])
}

@MainActor @Test func focusWatchPreservesReplacementCreatedByRescan() throws {
    let probe = WatchProbe()
    probe.observation = .gone
    probe.watch.watch(probe.record, state: { _ in .check }, rescan: { [unowned probe] _ in probe.start() })
    let first = try #require(probe.timers.first)
    first.fire()
    let second = try #require(probe.timers.last)
    #expect(!first.isValid && second.isValid)
    probe.watch.stop()
}
