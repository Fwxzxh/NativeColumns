import Columns
import Testing
import Foundation

@Test func slowAppBoundsLeadThroughDeadlineAndCatchUp() {
    for distance: CGFloat in [-2552, 1276, 10000] {
        let limiter = MotionLead(distance: distance)
        var positions: [CGFloat] = [0,0,0]
        for tick in 0..<500 {
            let next = limiter.constrained(1, confirmed: positions)
            for p in positions {
                #expect(abs((next * distance).rounded() - (p * distance).rounded()) <= MotionLead.limit)
            }
            positions[0] = next
            if tick % 2 == 0 { positions[1] = next }
            if tick % 4 == 3 { positions[2] = next }
            if positions.allSatisfy({ $0 == 1 }) { break }
        }
        #expect(positions == [1,1,1])
    }
}

@Test func leadHandlesBrakingAndShortMoves() {
    let limiter = MotionLead(distance: 1000)
    let back = limiter.constrained(-0.2, confirmed: [0.2,0.3])
    #expect(abs(back - 0.189) < 0.00001)
    #expect(limiter.constrained(0.25, confirmed: [0.2,0.3]) == 0.25)
    #expect(MotionLead(distance: 0).constrained(1, confirmed: [0]) == 1)
    #expect(MotionLead(distance: 80).constrained(1, confirmed: [0]) == 1)
}

@Test func busyProcessGetsOnlyOneStepOfCredit() {
    let lead = MotionLead(distance: 1000)
    #expect(lead.reference(confirmed: 0.2, submitted: nil) == 0.2)
    #expect(lead.reference(confirmed: 0.2, submitted: 0.27) == 0.27)
    let busy = lead.reference(confirmed: 0, submitted: 0.8)
    #expect(abs(lead.constrained(1, confirmed: [busy, 0.2]) - 0.222) < 0.00001)
    #expect(abs(lead.reference(confirmed: 0.5, submitted: 0) - 0.389) < 0.00001)
}

@Test func adaptiveMotionAcceleratesAndBrakesAcrossRefreshRates() {
    for fps in [60.0, 120, 165] {
        for distance in [-1908.0, 954, 3840] {
            let timing = Timing(style: .native, distance: distance)
            let dt = 1 / fps
            var lead = MotionLead(distance: distance)
            var previous = 0.0
            var steps = [Double]()
            for i in 1...150 {
                let sample = lead.sample(timing, elapsed: Double(i) * dt, interval: dt, pending: [])
                steps.append((sample.progress - previous) * abs(distance))
                previous = sample.progress
                if previous == 1 { break }
            }
            #expect(previous == 1)
            #expect(steps.allSatisfy { $0 >= 0 && $0 <= 320.001 })
            #expect(steps.max()! > steps[0] * 1.5)
            #expect(steps.last! < steps.max()! * 0.25)
        }
    }
}

@Test func pendingWritesAndMissedCallbacksPreserveTheTail() {
    var lead = MotionLead(distance: 1908)
    let timing = Timing(style: .smooth, distance: 1908)
    let dt = 1.0 / 60
    for i in 1...10 {
        let sample = lead.sample(timing, elapsed: Double(i) * dt, interval: dt, pending: [0])
        #expect(sample.progress * 1908 <= 112)
    }
    let resumed = lead.sample(timing, elapsed: 1, interval: dt, pending: [])
    #expect(resumed.progress < 0.2)
    var p = resumed.progress
    for _ in 0..<40 {
        let next = lead.sample(timing, elapsed: 1, interval: dt, pending: [])
        #expect(next.progress >= p)
        p = next.progress
    }
    #expect(p == 1)
}

@Test func fullWidthNavigationDoesNotCruiseAtTheLimit() {
    let timing = Timing(style: .native, distance: 1908)
    var lead = MotionLead(distance: 1908)
    var positions = [0]
    for tick in 1...20 {
        let sample = lead.sample(timing, elapsed: Double(tick) / 60, interval: 1.0 / 60, pending: [])
        positions.append(Int((1908 * sample.progress).rounded()))
        if sample.progress == 1 { break }
    }
    let steps = zip(positions.dropFirst(), positions).map { $0 - $1 }
    #expect(positions.last == 1908)
    #expect(steps[0] < steps[1] && steps[1] < steps[2])
    #expect(Set(steps).count >= steps.count - 2)
    #expect(steps.suffix(4).elementsEqual(steps.suffix(4).sorted(by: >)))
}

@Test func adaptiveRedirectKeepsIncomingVelocity() {
    let timing = Timing(style: .native, distance: -1908, velocity: 1500)
    var lead = MotionLead(distance: -1908)
    let start = lead.sample(timing, elapsed: 0, interval: 1.0 / 60, pending: [])
    #expect(abs(start.velocity - 1500) < 0.01)
}

@Test func nativeColumnRedirectBrakesAndSettlesWithoutOvershoot() {
    for speed in [-12000.0, -1500, 1500, 12000] {
        for distance in [90.0, 950, 1908] {
            let timing = Timing(style: .native, distance: distance, velocity: speed)
            var lead = MotionLead(distance: distance)
            var last = 0.0
            var returning = false
            for tick in 0...400 {
                let sample = lead.sample(timing, elapsed: Double(tick) / 1000, interval: 0.001, pending: [])
                if tick == 0 { #expect(abs(sample.velocity - speed) < 0.001) }
                let x = sample.progress * distance
                #expect(x >= -22 && x <= distance)
                if returning { #expect(x >= last) }
                if x > last { returning = true }
                if tick == 400 { #expect(x == distance && sample.velocity == 0) }
                last = x
            }
        }
    }
}

@Test func onlyNativeReversalsShortenTheMove() {
    for style in MotionStyle.allCases {
        for distance in [-1274.0, 1274.0] {
            let rest = Timing(style: style, distance: distance)
            let forward = Timing(style: style, distance: distance, velocity: distance * 3)
            let reverse = Timing(style: style, distance: distance, velocity: -distance * 3)
            #expect(forward.duration == rest.duration)
            #expect(reverse.duration == rest.duration * (style == .native ? 0.88 : 1))
            if style == .native {
                var lead = MotionLead(distance: distance)
                let first = lead.sample(reverse, elapsed: 0, interval: 1.0 / 60, pending: [])
                #expect(abs(first.velocity + distance * 3) < 0.001)
            }
        }
    }
}
