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
