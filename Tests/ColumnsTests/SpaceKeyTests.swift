import Foundation
import Testing
import Columns

@Test func nativeShortcutsUseCarbonModifiers() {
    func key(_ code: Int, _ flags: Int) -> KeyChord? {
        KeyChord(symbolic: ["enabled":true,"value":["parameters":[0,code,flags]]] as [String:Any])
    }
    #expect(key(4,393216)?.labels == ["⌃","⇧","H"])
    #expect(key(37,393216)?.labels == ["⌃","⇧","L"])
    #expect(key(29,1572864)?.labels == ["⌥","⌘","0"])
    #expect(key(65535,0) == nil)
    #expect(KeyChord(symbolic:["enabled":false]) == nil)
    #expect(Set(SpaceTarget.allCases.map(\.proposed)).count == 12)
    #expect(SpaceTarget.ten.proposed.labels == ["⌥","⇧","⌘","0"])
}

@Test func moveRespectsSpaceOrderAndEdges() {
    let ids: [UInt64] = [4,5,1,6]
    #expect(SpaceTarget.previous.destination(in:ids,current:4) == nil)
    #expect(SpaceTarget.next.destination(in:ids,current:6) == nil)
    #expect(SpaceTarget.three.destination(in:ids,current:4) == 1)
    #expect(SpaceTarget.next.destination(in:ids,current:5) == 1)
    #expect(SpaceTarget.one.destination(in:ids,current:4) == nil)
    #expect(SpaceTarget.ten.destination(in:ids,current:4) == nil)
    #expect(SpaceTarget.next.destination(in:ids,current:10) == nil)
}

@Test func systemFnArrowsAreDistinct() {
    #expect(KeyChord(123,133120) != KeyChord(123,2048))
    #expect(KeyChord(124,137728).labels == ["fn","⌃","⌥","⇧","→"])
    #expect(KeyChord(43,2048).labels == ["⌥",","])
    #expect(KeyChord(47,2048).labels == ["⌥","."])
}

@Test func moveRetainsOriginalFrameOnlyForTiledDestination() {
    let date = Date()
    let source = SavedWindow(space:4,id:8,pid:3,launch:date,frame:CGRect(x:30,y:40,width:800,height:550))
    let destination = SavedWindow(space:5,id:8,pid:3,launch:date,frame:.zero)
    var journal = Journal()
    journal.remember(source)
    journal.depart(source, to:5, tiled:true)
    #expect(journal.original(for:source) == nil)
    #expect(journal.original(for:destination) == source.frame)
    journal.depart(destination, to:4, tiled:false)
    #expect(journal.entries.isEmpty)
}
