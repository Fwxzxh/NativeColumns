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
