import Foundation
import Testing
@testable import Preview

@Test func restrictedToolsCannotChangeFocus() {
    let server = AgentServer(readOnly: true)
    #expect(server.arguments("focus", ["id":1]) == nil)
    #expect(server.arguments("visit_space", ["space":1]) == nil)
    #expect(server.arguments("navigate", ["direction":"left"]) == nil)
    #expect(server.arguments("overview", [:]) == ["overview"])
    #expect(server.arguments("find", ["query":"Mail","space":2]) == ["find","Mail","--space","2"])
    #expect(server.arguments("wait_settled", ["timeout":31]) == nil)
}

@Test func toolsValidateBeforeInvokingCLI() {
    let server = AgentServer(readOnly: false)
    #expect(server.arguments("focus", ["id":42,"space":3]) == ["focus","--id","42","--space","3"])
    #expect(server.arguments("visit_space", ["space":10]) == ["focus","--space","10"])
    #expect(server.arguments("navigate", ["direction":"next-tab"]) == ["navigate","next-tab"])
    for invalid: Any in [true, 0, -1, 1.5, 4294967296, "4", NSNull()] {
        #expect(server.arguments("focus", ["id":invalid]) == nil)
    }
    #expect(server.arguments("find", ["query":"--help"]) == nil)
    #expect(server.arguments("overview", ["unknown":true]) == nil)
    #expect(server.arguments("navigate", ["direction":"quit"]) == nil)
    #expect(server.arguments("focus", [:]) == nil)
}

@Test func rpcRequiresHandshakeAndIgnoresNotifications() {
    var server = AgentServer(readOnly: true)
    func send(_ json: String) -> AgentServer.Object? { server.respond(Data(json.utf8)) }
    let list = #"{"jsonrpc":"2.0","id":"test","method":"tools/list"}"#
    #expect(send(list)?["error"] != nil)
    #expect(send("{")?["error"] != nil)
    #expect(send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#)?["result"] != nil)
    #expect(send(list)?["error"] != nil)
    #expect(send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
    let response = send(list)
    #expect(response?["id"] as? String == "test")
    let result = response?["result"] as? AgentServer.Object
    #expect((result?["tools"] as? [AgentServer.Object])?.count == 4)
}

@Test func navigatorUsesRealSpaceNumbersAndIncludesHiddenTabs() throws {
    let json = """
    [{"spaceNumber":2,"current":false,"source":"snapshot","windows":[]},
     {"spaceNumber":10,"current":true,"source":"live","windows":[
      {"id":12,"app":"Mail","bundle":"com.apple.mail","spaceNumber":10,"focused":false,"tab":1,"visibility":"hiddenTab"},
      {"id":13,"app":"Slack","bundle":"slack","spaceNumber":10,"focused":true,"tab":2,"visibility":"full"}]}]
    """
    var state = NavigatorState(spaces: try JSONDecoder().decode([NavigatorSpace].self, from: Data(json.utf8)))
    state.select(10)
    #expect(state.index == 1)
    state.step(1, desktop: false)
    #expect(state.results[state.index].id == 12)
    state.step(1, desktop: true)
    #expect(state.number == 2 && state.results.isEmpty)
    state.step(-1, desktop: false)
    state.query = " APPLE "
    #expect(state.results.map(\.id) == [12])
    state.step(-1, desktop: true)
    #expect(state.number == 10 && state.query.isEmpty)
}

@Test func structuredMCPResultsPreserveLegacyText() throws {
    let data = Data(#"[{"id":123}]"#.utf8)
    let reply = LocalCLI.Reply(data: data, ok: true)
    for (name, key) in [("overview", "spaces"), ("find", "windows")] {
        let result = AgentServer.payload(reply, tool: name, structured: true)
        let object = try #require(result["structuredContent"] as? AgentServer.Object)
        #expect((object[key] as? [[String:Int]])?.first?["id"] == 123)
        let content = try #require(result["content"] as? [[String:String]])
        #expect(content.first?["text"] == String(decoding: data, as: UTF8.self))
        #expect(AgentServer.payload(reply, tool: name, structured: false)["structuredContent"] == nil)
    }
    let failed = LocalCLI.Reply(data: data, ok: false)
    #expect(AgentServer.payload(failed, tool: "find", structured: true)["structuredContent"] == nil)
}

@Test func ensureVisibleRequiresNavigationAndAnExplicitID() {
    let server = AgentServer(readOnly: false)
    #expect(server.arguments("ensure_visible", ["id":42,"space":4]) == ["ensure-visible","--id","42","--space","4"])
    #expect(server.arguments("ensure_visible", ["id":42]) == ["ensure-visible","--id","42"])
    #expect(server.arguments("ensure_visible", ["space":4]) == nil)
    #expect(server.arguments("ensure_visible", ["id":false]) == nil)
    #expect(AgentServer(readOnly: true).arguments("ensure_visible", ["id":42]) == nil)
}

@Test func contextIsReadOnlyAndValidatesItsScope() {
    let server = AgentServer(readOnly: true)
    #expect(server.arguments("context", [:]) == ["context"])
    #expect(server.arguments("context", ["apps":["Slack","Apple Mail"],"space":10,"limit":3]) ==
            ["context","Slack","Apple Mail","--space","10","--limit","3"])
    #expect(server.arguments("context", ["id":9]) == ["context","--id","9"])
    #expect(server.arguments("context", ["apps":["Mail"],"id":9]) == nil)
    #expect(server.arguments("context", ["limit":51]) == nil)
    for bad: Any in [[], ["--titles"], [" "], [1], "Slack", Array(repeating: "x", count:17)] {
        #expect(server.arguments("context", ["apps":bad]) == nil)
    }
}

@Test func contextFiltersByAppOrBundleAndPreservesHiddenTabs() throws {
    let filter = ContextFilter(apps: ["SLACK","apple.mail"], id: nil)
    #expect(filter.matches(id: 1, app: "Slack", bundle: ""))
    #expect(filter.matches(id: 2, app: "Mail", bundle: "com.apple.Mail"))
    #expect(!filter.matches(id: 3, app: "Discord", bundle: ""))
    let hidden = AgentContext.Item(id: 1, app: "Slack", spaceNumber: 4, column: 1, row: nil,
                                   tab: 2, selected: false, focused: false, visibility: .hiddenTab)
    let active = AgentContext.Item(id: 2, app: "Mail", spaceNumber: 4, column: 2, row: 1,
                                   tab: nil, selected: nil, focused: true, visibility: .full)
    let small = AgentContext(currentSpace: 4, items: [hidden,active], limit: 1)
    #expect(small.total == 2 && small.truncated && small.windows.first?.id == 2)
    let all = AgentContext(currentSpace: 4, items: [hidden,active], limit: 8)
    #expect(!all.truncated && all.windows.last?.selected == false)
    let json = String(decoding: try JSONEncoder().encode(all), as: UTF8.self)
    #expect(!json.contains("frame") && !json.contains("visiblePoint") && !json.contains("bundle"))
}
