import Columns
import Testing

@Test func pacingFavorsLeadingColumnAndCompensatesSlowProcesses() {
    var pacing = AdaptiveMotion()
    let left = pacing.delays([(1,0), (2,500), (3,500)], intervalMs: 6)
    #expect(left[1] == 0)
    #expect(left[2] == left[3])
    #expect((left[2] ?? 0) > 0)
    let right = pacing.delays([(2,500), (1,0)], intervalMs: 6)
    #expect(right[2] == 0)
    #expect((right[1] ?? 0) > 0)
    pacing.observe(pid: 2, ms: 40)
    #expect(pacing.delays([(1,0),(2,500)], intervalMs: 6)[2] == 0)
    #expect(pacing.delays([(2,500),(1,0)], intervalMs: 5)[1] == 1)
    #expect(pacing.delays([(2,500),(2,0)], intervalMs: 5)[2] == 0)
}

@Test func overlapSamplesMeasureDistinctEpisodesAndStopAtScreenEdges() {
    var history = OverlapHistory()
    history.sample(gap: -2, at: 0)
    history.sample(gap: -5, at: 0.01)
    history.sample(gap: nil, at: 0.02)
    history.sample(gap: -1, at: 1)
    history.sample(gap: 0, at: 1.5)
    #expect(history.depths == [2,5,1])
    #expect(history.durations == [20,500])
}
