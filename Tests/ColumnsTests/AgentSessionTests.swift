import Foundation
import Testing
import Columns
@testable import Preview

@Test func sessionChecksInputSpaceProcessAndWindowButAllowsMovement() {
    let launch = Date()
    func window(_ id: UInt32, pid: Int32 = 10, x: CGFloat = 0, time: Date? = nil) -> SavedWindow {
        SavedWindow(space: 3, id: id, pid: pid, launch: time ?? launch,
                    frame: CGRect(x: x, y: 0, width: 640, height: 480))
    }
    let input = SessionInput(counts: [0,0,0,0,0])
    let expected = SessionFocus(space: 3, window: window(2))
    let session = AgentSession(id: UUID(), origin: window(1), input: input, started: 0, expected: expected)
    #expect(session.permits(SessionFocus(space: 3, window: window(2,x: 200)), input: input))
    #expect(!session.permits(SessionFocus(space: 3, window: window(1)), input: input))
    #expect(!session.permits(SessionFocus(space: 4, window: window(2)), input: input))
    #expect(!session.permits(SessionFocus(space: 3, window: nil), input: input))
    #expect(!session.permits(SessionFocus(space: 3, window: window(2,pid: 11)), input: input))
    #expect(!session.permits(SessionFocus(space: 3, window: window(2,time: launch.addingTimeInterval(1))), input: input))
    #expect(session.inputAfterVisiting(3) == input)
    #expect(session.inputAfterVisiting(4).counts == [1,0,0,0,0])
    #expect(session.inputAfterVisiting(4).counts != [2,0,0,0,0])
    #expect(session.inputAfterVisiting(4).counts != [1,1,0,0,0])
    for i in input.counts.indices {
        var counts = input.counts
        counts[i] += 1
        #expect(!session.permits(expected, input: SessionInput(counts: counts)))
    }
}

@Test func sessionToolsRequireExplicitValidTokensAndNavigationMode() {
    let server = AgentServer(readOnly: false)
    let reader = AgentServer(readOnly: true)
    let token = UUID().uuidString
    #expect(server.arguments("session_begin", [:]) == ["session","begin"])
    #expect(reader.arguments("session_begin", [:]) == nil)
    for command in ["end","cancel"] {
        let tool = "session_" + command
        #expect(server.arguments(tool, ["session":token]) == ["session",command,token])
        #expect(server.arguments(tool, [:]) == nil)
        #expect(reader.arguments(tool, ["session":token]) == nil)
    }
    #expect(server.arguments("focus", ["id":2,"session":token]) == ["session","run",token,"focus","--id","2"])
    #expect(server.arguments("navigate", ["direction":"left","session":token]) == ["session","run",token,"navigate","left"])
    #expect(server.arguments("visit_space", ["space":4,"session":token]) == ["session","run",token,"focus","--space","4"])
    #expect(server.arguments("ensure_visible", ["id":5,"session":token]) == ["session","run",token,"ensure-visible","--id","5"])
    #expect(server.arguments("focus", ["id":2,"session":"bad"]) == nil)
    #expect(server.arguments("context", ["session":token]) == nil)
}
