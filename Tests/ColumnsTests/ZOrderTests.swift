import Columns
import Foundation
import Testing

@Test func passkeyCoveredThenRaisedDoesNotCountAsAnotherOpening() throws {
    let browser = CGRect(x: 0, y: 0, width: 1600, height: 1100)
    let panel = CGRect(x: 400, y: 100, width: 480, height: 570)
    let initial = ZOrder(bundle: WindowRules.ardia, rows: [(1,0,browser),(2,0,panel)], previous: [1])
    #expect(initial.appeared == [2])
    #expect(initial.windows[1].coveredBy == 1)
    #expect(initial.windows[1].passkeySize)
    let front = ZOrder(bundle: WindowRules.ardia, rows: [(2,0,panel),(1,0,browser)], previous: [1,2])
    #expect(front.appeared.isEmpty && front.disappeared.isEmpty)
    #expect(front.windows[0].coveredBy == nil)
    #expect(front.windows.map(\.id) == [2,1])
    let closed = ZOrder(bundle: WindowRules.ardia, rows: [(1,0,browser)], previous: [2,1])
    #expect(closed.disappeared == [2])
    let json = String(decoding: try JSONEncoder().encode(initial), as: UTF8.self)
    #expect(!json.contains("title") && !json.contains("url"))
}

@Test func partialOverlapAndUnrelatedAppDoNotImplyHiddenPasskey() {
    let f = CGRect(x: 30, y: 50, width: 480, height: 570)
    let order = ZOrder(bundle: "other", rows: [(9,3,f.offsetBy(dx: 1,dy: 0)),(10,0,f)], previous: [])
    #expect(!order.windows[1].passkeySize)
    #expect(order.windows[1].coveredBy == nil)
}
