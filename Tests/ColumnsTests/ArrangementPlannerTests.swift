import Columns
import Foundation
import Testing
@testable import Preview

private struct PlannerFixture {
    let records = (1...4).map { id in
        SavedWindow(space: 7, id: UInt32(id), pid: Int32(id), launch: Date(timeIntervalSince1970: 10), frame: .zero)
    }
    var settings = WorkspaceConfig()
    var journal = Journal()
    var layout = Strip()
    var current = true
    var area = CGRect(x: 0, y: 0, width: 1800, height: 1000)

    init() {
        settings.modes["desk"] = .tiling
        layout.update(windows: [1, 2, 3], focused: 3)
        for record in records.prefix(3) { journal.remember(record) }
        journal.capture(layout, in: 7)
    }

    func plan(_ edit: Arrangement, live: Strip? = nil, inventory: [SavedWindow]? = nil,
              bundle: String = "") throws -> ArrangementPlanner.Plan {
        let space = SpaceInfo(id: 7, key: "desk", number: 1, current: current)
        let planner = ArrangementPlanner(space: space, settings: settings, area: area, layout: live, journal: journal)
        return try planner.plan(edit, targets: records.filter { edit.ids.contains($0.id) },
                                inventory: (inventory ?? records).map { ($0, bundle) })
    }
}

private func expectPlanFailure(_ code: String, _ make: () throws -> ArrangementPlanner.Plan) {
    do {
        _ = try make()
        Issue.record("Expected \(code)")
    } catch let error as AgentError { #expect(error.error == code) }
    catch { Issue.record("Unexpected error: \(error)") }
}

@Test func activeArrangementRequiresLiveLayoutAndBackedUpTargets() {
    var fixture = PlannerFixture()
    expectPlanFailure("window_changed") { try fixture.plan(.balance) }
    expectPlanFailure("window_changed") { try fixture.plan(.swap(1, 4), live: fixture.layout) }
    fixture.journal.forget(fixture.records[0])
    expectPlanFailure("window_changed") { try fixture.plan(.swap(1, 2), live: fixture.layout) }
    fixture.settings.modes["desk"] = .floating
    expectPlanFailure("floating_space") { try fixture.plan(.balance, live: fixture.layout) }
}

@Test func activePlanPreservesFocusAndDoesNotCommitSnapshot() throws {
    let fixture = PlannerFixture()
    let result = try fixture.plan(.swap(1, 2), live: fixture.layout)
    #expect(result.layout.order == [2, 1, 3])
    #expect(result.layout.current == 3)
    #expect(result.snapshot.survivingLayout(fixture.records)?.order == result.layout.order)
    #expect(!result.snapshot.contains(fixture.records[3]))
    #expect(fixture.journal.snapshots?[7]?.survivingLayout(fixture.records)?.order == [1, 2, 3])
}

@Test func backgroundPlanUsesSnapshotSurvivorsAndOnlyRequestedNewWindows() throws {
    var fixture = PlannerFixture()
    fixture.current = false
    let reused = SavedWindow(space: 7, id: 2, pid: 22, launch: Date(timeIntervalSince1970: 20), frame: .zero)
    let live = [fixture.records[0], reused, fixture.records[2], fixture.records[3]]
    let plan = try fixture.plan(.swap(1, 4), inventory: live)
    #expect(plan.layout.order == [4, 3, 1])
    #expect(plan.snapshot.lastFocused == 3)
    #expect(!plan.snapshot.contains(reused))
    #expect(plan.snapshot.contains(fixture.records[3]))
    fixture.journal.exceptions = [fixture.records[3]]
    expectPlanFailure("window_changed") { try fixture.plan(.swap(1, 4), inventory: live) }
}

@Test func backgroundPlanPrefersMemoryAndCanStartWithoutSnapshot() throws {
    var fixture = PlannerFixture()
    fixture.current = false
    var live = Strip()
    live.update(windows: [3, 1], focused: 1)
    let fromMemory = try fixture.plan(.swap(1, 3), live: live)
    #expect(fromMemory.layout.order == [1, 3])
    #expect(fromMemory.layout.current == 1)
    fixture.journal = Journal()
    let new = try fixture.plan(.pair(2, 4, width: 60))
    #expect(new.layout.order == [2, 4])
}

@Test func arrangementChecksMinimumsGapsAndAmbiguousInventory() throws {
    var fixture = PlannerFixture()
    fixture.area.size.height = 520
    let rows = Arrangement.group(1, 2, tabs: false)
    expectPlanFailure("invalid_layout") { try fixture.plan(rows, live: fixture.layout, bundle: "com.spotify.client") }
    fixture.area.size.height = 516
    fixture.settings.gaps.inner = 13
    expectPlanFailure("invalid_layout") { try fixture.plan(rows, live: fixture.layout, bundle: "dev.zed.zed") }
    fixture.settings.gaps.inner = 12
    _ = try fixture.plan(rows, live: fixture.layout, bundle: "dev.zed.zed")
    expectPlanFailure("window_changed") {
        try fixture.plan(.balance, live: fixture.layout, inventory: fixture.records + [fixture.records[0]])
    }
}
