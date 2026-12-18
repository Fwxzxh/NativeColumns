import Testing
import Foundation
import Columns

@Test func transferRequiresDistinctOrderedSpaceTiles() {
    let a = CGRect(x: 30,y: 8,width: 120,height: 80)
    let b = a.offsetBy(dx: 140,dy: 0)
    let spaces: [UInt64] = [7,3]
    #expect(SpaceTransfer.destination(3, spaces: spaces, tiles: [a,b]) == CGPoint(x: 170,y: 8))
    #expect(SpaceTransfer.destination(3, spaces: spaces, tiles: [b,a]) == nil)
    #expect(SpaceTransfer.destination(3, spaces: spaces, tiles: [a]) == nil)
    #expect(SpaceTransfer.destination(3, spaces: spaces, tiles: [a,b,b]) == nil)
    #expect(SpaceTransfer.destination(3, spaces: spaces, tiles: [a,a]) == nil)
    #expect(SpaceTransfer.destination(4, spaces: spaces, tiles: [a,b]) == nil)
}

@Test func transferRejectsAmbiguousOrMissingThumbnail() {
    let w = CGRect(x: 20,y: 230,width: 300,height: 160)
    let other = w.offsetBy(dx: 400,dy: 0)
    #expect(SpaceTransfer.thumbnail(frame: w, candidates: [w,other]) == CGPoint(x: 170,y: 310))
    #expect(SpaceTransfer.thumbnail(frame: w, candidates: [other]) == nil)
    #expect(SpaceTransfer.thumbnail(frame: w, candidates: [w,w]) == nil)
    #expect(SpaceTransfer.thumbnail(frame: .zero, candidates: [w]) == nil)
}
