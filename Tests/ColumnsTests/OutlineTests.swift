import Foundation
import Testing
import Columns

@Test func cornerSamplesPreserveOrderFractionsAndSquareEdges() throws {
    let size = CGSize(width: 400, height: 250)
    let sample = try #require(OutlineCorners([11.5, 16, 28, 0]))
    #expect(sample.outerRadii(size: size, margin: 4) == [15.5, 20, 32, 0])
    #expect(OutlineCorners([16]) == OutlineCorners(uniform: 16))
    #expect(OutlineCorners([1,2]) == nil)
    #expect(OutlineCorners([-.infinity]) == nil)
    #expect(OutlineCorners([0,0,0,.nan]) == nil)
    #expect(OutlineCorners([-1]) == nil)
    #expect(OutlineCorners(uniform: 500).outerRadii(size:size, margin:2) == [127,127,127,127])
}

@Test func borderRemainsOutsideAtScreenEdge() {
    let screen = CGRect(x:0, y:0, width:1440, height:900)
    let frame = CGRect(x:-60, y:30, width:800, height:870)
    #expect(OutlineGeometry.bounds(frame,screen:screen,width:2,gap:3) ==
            CGRect(x:-65,y:-5,width:810,height:880))
    #expect(OutlineGeometry.bounds(frame,screen:screen,width:2,gap:9) == nil)
}

@Test func cacheSeparatesIdenticalFramesAndRetriesMissingValues() {
    var cache = CornerCache()
    var reads = 0
    func resolve(_ id: UInt32, _ pid: Int32, _ w: CGFloat, _ time: Double, _ radius: CGFloat?) -> CGFloat {
        cache.resolve(id:id,pid:pid,size:CGSize(width:w,height:300),now:time,fallback:16) {
            reads += 1
            return radius.map { OutlineCorners(uniform:$0) }
        }.values[0]
    }
    #expect(resolve(7,1,500,0,28) == 28)
    #expect(resolve(8,1,500,0,11.5) == 11.5)
    #expect(resolve(7,1,500,1,nil) == 28)
    #expect(reads == 2)
    #expect(resolve(7,1,510,1,12) == 12)
    #expect(resolve(7,2,510,1,nil) == 16)
    #expect(resolve(7,2,510,2,0) == 0)
    #expect(resolve(7,2,510,6,28) == 28)
    #expect(reads == 6)
}

@Test func focusEntranceDoesNotPulseOnRefresh() {
    var state = FocusEntrance()
    func focus(_ id: UInt32, _ time: Double, visible: Bool = true, owner: Int32 = 5) -> FocusEntrance.Effect? {
        state.transition(id:id, owner:owner, visible:visible, time:time, style:.native, speed:1, reduceMotion:false)
    }
    #expect(focus(1,0,visible:false)?.duration == 0.18)
    #expect(focus(1,0.05) == nil)
    #expect(focus(2,0.1)?.rapid == true)
    #expect(focus(1,0.15)?.duration == 0.075)
    #expect(focus(1,0.5) == nil)
    #expect(focus(1,0.6,owner:6)?.rapid == false)
    #expect(focus(1,1,visible:false,owner:6)?.duration == 0.18)
}

@Test func outlineHonorsMotionPreferencesAndBoundsDuration() {
    var state = FocusEntrance()
    func enter(_ style: MotionStyle, _ speed: Double, _ time: Double, reduce: Bool = false) -> Double? {
        state.transition(id:1, owner:2, visible:false, time:time, style:style,
                         speed:speed, reduceMotion:reduce)?.duration
    }
    #expect(enter(.instant,1,0) == nil)
    #expect(enter(.spring,1,1,reduce:true) == nil)
    #expect(enter(.smooth,0.5,2) == 0.25)
    #expect(enter(.native,1.5,3) == 0.12)
}
