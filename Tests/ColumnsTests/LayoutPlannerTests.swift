import Columns
import Foundation
import Testing
@testable import Preview

private struct PlanningScene {
    let area = CGRect(x: 0, y: 30, width: 2560, height: 1410)
    var gaps = Gaps()
    var strip = Strip()
    let live = (1...3).map { id in
        SavedWindow(space: 4, id: UInt32(id), pid: 10, launch: .distantPast,
                    frame: CGRect(x: id * 100, y: 50, width: 800, height: 700))
    }
    let sizes: [UInt32: CGSize] = [1: .zero, 2: .zero, 3: .zero]

    init() {
        gaps.left = 8
        gaps.right = 20
        gaps.inner = 16
        strip.update(windows: [1, 2, 3], focused: 2)
    }

    func planner(_ layout: Strip?, journal: Journal = Journal()) -> LayoutPlanner {
        LayoutPlanner(space: 4, area: area, gaps: gaps, layout: layout, journal: journal)
    }
}

@Test func layoutPlannerTranslatesCachedFramesWithoutReadingWindowDetails() throws {
    let scene = PlanningScene()
    var strip = scene.strip
    let area = scene.gaps.container(scene.area)
    let frames = strip.allFrames(in: area, minimums: scene.sizes, focus: 2, gap: scene.gaps.spacing)
    func unexpected<T>(_ value: T) -> T { Issue.record("Cached navigation requested window details"); return value }
    let result = scene.planner(strip).plan(command: .right, from: 2, expected: 3, newArrival: false,
                                          cachedFrames: frames, live: unexpected(scene.live),
                                          initialWidths: unexpected([:]), minimums: unexpected(scene.sizes)) { _, _ in
        Issue.record("Cached navigation requested reinsertion")
    }
    let plan = try #require(result)
    var reference = strip
    _ = reference.navigate(.right, from: 2)
    let fresh = reference.allFrames(in: area, minimums: scene.sizes, focus: 3, gap: scene.gaps.spacing)
    #expect(plan.frames == fresh)
    #expect(plan.focus == 3 && plan.strip.current == 3)
    #expect(plan.travel == strip.offset - reference.offset && plan.travel < 0)
}

@Test func layoutPlannerRecomputesIncompleteFramesAndRejectsStaleSteps() throws {
    let scene = PlanningScene()
    var reads = 0
    func sizes() -> [UInt32: CGSize] { reads += 1; return scene.sizes }
    func navigate(_ expected: UInt32) -> LayoutPlanner.Plan? {
        scene.planner(scene.strip).plan(command: .right, from: 2, expected: expected, newArrival: false,
                                        cachedFrames: [1: scene.area], live: scene.live,
                                        initialWidths: [:], minimums: sizes()) { _, _ in }
    }
    let stale = navigate(1)
    #expect(stale == nil && reads == 0)
    let plan = try #require(navigate(3))
    #expect(plan.frames.count == 3 && reads == 1)
    #expect(scene.strip.current == 2)
}

@Test func layoutPlannerStartsInScreenOrderAndAppliesInitialWidths() throws {
    let scene = PlanningScene()
    let result = scene.planner(nil).plan(command: .tile, from: 1, expected: nil, newArrival: false,
                                         cachedFrames: nil, live: Array(scene.live.reversed()),
                                         initialWidths: [1: 70], minimums: scene.sizes) { _, _ in }
    let plan = try #require(result)
    #expect(plan.strip.order == [1, 2, 3])
    let first = try #require(plan.frames[1])
    #expect(first.minX == scene.gaps.box(scene.area).minX)
    #expect(first.width == ((scene.gaps.box(scene.area).width - scene.gaps.spacing) * 0.7).rounded())
}

@Test func layoutPlannerRecallsSelectedTabBeforeApplyingGeometry() throws {
    let scene = PlanningScene()
    var saved = scene.strip
    _ = saved.navigate(.moveLeft, from: 2)
    _ = saved.navigate(.toggleTabs, from: 2)
    var journal = Journal()
    for window in scene.live { journal.remember(window) }
    journal.capture(saved, in: 4)
    let result = scene.planner(nil, journal: journal).plan(command: .tile, from: 3, expected: nil,
        newArrival: false, cachedFrames: nil, live: scene.live, initialWidths: [:], minimums: scene.sizes) { _, _ in }
    let plan = try #require(result)
    #expect(plan.recalledFocus == 2 && plan.focus == 2)
    #expect(plan.frames[1] != nil && plan.frames[1] == plan.frames[2])
}

@Test func layoutPlannerReinsertsLateWindowsBeforeConsideringOpeningAnimation() throws {
    let scene = PlanningScene()
    var current = Strip()
    current.update(windows: [1, 2], focused: 1)
    for restored in [false, true] {
        let result = scene.planner(current).plan(command: nil, from: 3, expected: nil, newArrival: true,
            cachedFrames: nil, live: scene.live, initialWidths: [:], minimums: scene.sizes) { strip, records in
            #expect(records == scene.live)
            if restored { strip = scene.strip }
        }
        let plan = try #require(result)
        #expect(plan.opening == (restored ? nil : 3))
        #expect(plan.strip.order == (restored ? [1, 2, 3] : [1, 3, 2]))
    }
}
