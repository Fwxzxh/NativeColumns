import Foundation
import Testing
import Columns

@Test func rapidNavigationEqualsFreshLayout() throws {
    var strip = Strip()
    let area = CGRect(x: 0,y: 30,width: 2560,height: 1410)
    let sizes: [UInt32: CGSize] = [1: CGSize(width: 400,height: 250), 2: CGSize(width: 90,height: 48),
                                    3: CGSize(width: 90,height: 48), 4: CGSize(width: 360,height: 240)]
    strip.update(windows: [1,2,3,4], focused: 1)
    _ = strip.navigate(.fullWidth, from: 1)
    _ = strip.navigate(.groupLeft, from: 4)
    var focus: UInt32 = 1
    var frames = strip.allFrames(in: area, minimums: sizes, focus: focus)
    var reference = strip
    let sequence: [Command] = [.right,.left,.right,.right,.left,.right,.left,.left]
    for i in 0..<4000 {
        let key = sequence[i % sequence.count]
        let expected = reference.navigate(key, from: focus)
        let moved = strip.navigate(key, from: focus)
        let next = try #require(moved)
        #expect(next == expected)
        focus = next
        let shifted = strip.translating(frames,focus: focus,in: area)
        frames = try #require(shifted)
        #expect(frames == reference.allFrames(in: area,minimums: sizes,focus: focus))
        #expect(strip.offset == reference.offset)
    }
    frames.removeValue(forKey: 3)
    #expect(strip.translating(frames,focus: focus,in: area) == nil)
}

@Test func slowDisplayWritesCannotStarveMotion() {
    var budget = FrameBudget()
    budget.completed(cost: 0.020)
    let results = (0...10).map { i in
        budget.shouldRender(now: 1, target: 0.99, interval: 0.006, first: i == 0, final: i == 10)
    }
    #expect(results.first == true && results.last == true)
    #expect(results.contains(false))
    #expect(zip(results,results.dropFirst()).allSatisfy { $0 || $1 })
    budget.completed(cost: 0.001)
    let ready = budget.shouldRender(now: 1, target: 1.006, interval: 0.006, first: false, final: false)
    #expect(ready)
}

@Test func boundedLatencySummary() {
    var stats = LatencyStats()
    for i in 1...300 { stats.append(Double(i)/1000) }
    #expect(stats.summary["count"] == 256)
    #expect(stats.summary["median"] == 172)
    #expect(stats.summary["p95"] == 288)
    #expect(stats.summary["firstHalfMedian"] == 108)
    #expect(stats.summary["lastHalfMedian"] == 236)
}
