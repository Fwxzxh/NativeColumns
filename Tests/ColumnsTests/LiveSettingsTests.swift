import Columns
import Foundation
import Testing
@testable import Preview

@Test func appearanceValidatesTheWholePatch() throws {
    try LiveSettings.validate(["speed":"1.1", "slideMS":"380", "delayMS":"0", "showSpaceNumber":"false",
                               "mode":"async","braking":"0.95","style":"spring","accent":"mint"])
    for bad in ["speed=nan","speed=1.6","delayMS=-1","slideMS=0","rollMS=651","showSpaceNumber=1",
                "mode=wrong","style=unknown","accent=red","hidden=true","borderGap=9","speed=1"] {
        #expect(throws: AgentError.self) { try SettingsRequest(arguments: ["appearance","set","speed=1",bad]) }
    }
    #expect(throws: AgentError.self) { try LiveSettings.validate(["speed":"nan"]) }
    #expect(throws: AgentError.self) { try LiveSettings.validate(["speed":"1.6"]) }
}

@Test func settingsRespectMCPReadOnly() {
    let reader = AgentServer(readOnly: true)
    let writer = AgentServer(readOnly: false)
    #expect(reader.arguments("appearance_show", [:]) == ["appearance","show"])
    #expect(reader.arguments("shortcuts_show", [:]) == ["shortcuts","show"])
    #expect(reader.arguments("appearance_set", ["delayMS":"130"]) == nil)
    #expect(reader.arguments("shortcut_set", ["command":"left","binding":"alt+h"]) == nil)
    #expect(reader.arguments("shortcut_reset", ["command":"left"]) == nil)
    #expect(writer.arguments("appearance_set", ["delayMS":"130","outline":"true"]) == ["appearance","set","delayMS=130","outline=true"])
    #expect(writer.arguments("appearance_set", ["delayMS":true]) == nil)
    #expect(writer.arguments("appearance_set", [:]) == nil)
    #expect(writer.arguments("appearance_set", ["delayMS":"-1"]) == nil)
    #expect(writer.arguments("shortcut_set", ["command":"left","binding":"alt+h"]) == ["shortcuts","set","left","alt+h"])
    #expect(writer.arguments("shortcut_reset", ["command":"left"]) == ["shortcuts","reset","left"])
}

@Test func allNativeBindingsRoundTrip() throws {
    #expect(Shortcut.all.count == Command.allCases.count)
    for base in Shortcut.all {
        let parsed = try Shortcut(command: base.command, binding: base.binding)
        #expect(parsed.chord == base.chord)
    }
    for invalid in ["a","shift+a","alt+alt+y","ctrl+","alt+f20","ctrl+shift+cmd","ctrl++q"] {
        #expect(throws: AgentError.self) { try Shortcut(command: .tile, binding: invalid) }
    }
}

@Test func validateIndividualShortcutConflicts() throws {
    var keys = NativeKeys()
    keys.verified = true
    let duplicate = try Shortcut(command: .tile, binding: "alt+right")
    #expect(throws: AgentError.self) { try duplicate.validate(against: Shortcut.all, system: keys, transfers: []) }
    let target = try Shortcut(command: .tile, binding: "ctrl+alt+shift+h")
    #expect(throws: AgentError.self) { try target.validate(against: Shortcut.all, system: keys, transfers: [.previous]) }
    try target.validate(against: Shortcut.all, system: keys, transfers: [])
    keys.reserved.insert(target.chord)
    #expect(throws: AgentError.self) { try target.validate(against: Shortcut.all, system: keys, transfers: []) }
}

@Test func retiringProcessOnlyRemovesItsOwnFloatingExceptions() {
    var journal = Journal()
    var strip = Strip()
    strip.update(windows: [1,2,3], focused: 1)
    let live = (1...3).map { id in
        SavedWindow(space: id == 3 ? 2 : 1, id: UInt32(id), pid: 9,
                    launch: id == 1 ? .distantPast : .distantFuture, frame: .zero)
    }
    for window in live { journal.detach(window, from: strip, live: live) }
    let removed = journal.removeFloating(pid: 9, launched: .distantPast)
    #expect(removed)
    #expect(journal.exceptions?.map(\.id) == [2,3])
    let repeated = journal.removeFloating(pid: 9, launched: .distantPast)
    #expect(!repeated)
}

@Test func removingSelectedTabKeepsNearestSurvivorAndHonorsExternalFocus() {
    var s = Strip()
    s.update(windows: [1,2,3,4], focused: 2)
    _ = s.navigate(.moveLeft, from: 2)
    _ = s.navigate(.moveLeft, from: 3)
    _ = s.navigate(.toggleTabs, from: 2)
    #expect(s.tabGroups.first?.selected == 2)
    var external = s
    s.update(windows: [1,3,4], focused: nil)
    #expect(s.current == 3)
    #expect(s.tabGroups.first?.selected == 3)
    external.update(windows: [1,3,4], focused: 4)
    #expect(external.current == 4)
    #expect(external.tabGroups.first?.selected == 3)
    s.update(windows: [], focused: nil)
    #expect(s.current == nil)
}
