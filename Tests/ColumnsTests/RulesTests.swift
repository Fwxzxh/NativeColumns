import Foundation
import Testing
import Columns

private func standard(_ app: String = "test") -> WindowFacts {
    var facts = WindowFacts(app)
    facts.role = "AXWindow"
    facts.subrole = "AXStandardWindow"
    facts.movable = true
    facts.resizable = true
    return facts
}

@Test func nativeUtilitiesStayFloating() {
    for name in ["SystemPreferences", "iphonesimulator", "PhotoBooth", "Calculator", "ScreenContinuity", "ScreenSharing", "remotedesktop"] {
        #expect(WindowRules.classify(standard("com.apple." + name)).mode == .floating)
    }
    #expect(WindowRules.classify(standard("com.apple.finder")).mode == .tiled)
    #expect(WindowRules.classify(standard("com.apple.Spotlight")).mode == .ignored)
    #expect(WindowRules.classify(standard("com.apple.inputmethod.Kotoeri")).mode == .ignored)
}

@Test func noPetOrOverlays() {
    var w = standard("com.openai.codex")
    #expect(WindowRules.classify(w).mode == .tiled)
    w.layer = 3
    w.subrole = "AXDialog"
    #expect(WindowRules.classify(w).mode == .ignored)
    w = standard()
    w.child = true
    #expect(WindowRules.classify(w).mode == .ignored)
    w = standard()
    w.fullscreen = true
    #expect(WindowRules.classify(w).mode == .ignored)
    w = standard()
    w.minimized = true
    #expect(WindowRules.classify(w).mode == .ignored)
}

@Test func dialogsAndIncompleteFacts() {
    var w = WindowFacts("unknown")
    #expect(WindowRules.classify(w).mode == .deferred)
    w = standard()
    w.resizable = nil
    #expect(WindowRules.classify(w).mode == .deferred)
    w.resizable = false
    #expect(WindowRules.classify(w).mode == .floating)
    w = standard()
    w.modal = true
    #expect(WindowRules.classify(w).mode == .floating)
    w.modal = false
    w.subrole = "AXDialog"
    #expect(WindowRules.classify(w).mode == .floating)
}

@Test func pictureInPictureOnlyForBrowsers() {
    for title in ["Picture-in-Picture", "Picture in picture", "Imagen dentro de imagen"] {
        var browser = standard("com.google.Chrome")
        browser.title = title
        #expect(WindowRules.classify(browser).mode == .ignored)
        var other = standard("dev.zed.Zed")
        other.title = title
        #expect(WindowRules.classify(other).mode == .tiled)
    }
}

@Test func unequalColumnsAndNarrowDisplay() {
    var strip = Strip()
    strip.update(windows: [1,2], focused: 1)
    let sizes: [UInt32: CGSize] = [1: AppSizeConstraints.minimum("com.openai.codex"),
                                   2: AppSizeConstraints.minimum("dev.zed.Zed")]
    let area = CGRect(x: 0,y: 30,width: 1280,height: 800)
    let frames = strip.constrained(in: area, minimums: sizes, focus: 1)
    #expect(frames[1]?.width == 800)
    #expect(frames[2]?.width == 622)
    #expect(frames[2]?.maxX == 1446)
    let narrow = CGRect(x: 0,y: 30,width: 1024,height: 800)
    #expect(strip.constrained(in: narrow, minimums: sizes, focus: 2)[2]?.maxX == narrow.maxX - 12)
    #expect(strip.constrained(in: narrow, minimums: sizes, focus: 1)[1]?.width == 800)
    #expect(strip.constrained(in: CGRect(x: 0,y: 0,width: 700,height: 500), minimums: sizes, focus: 1).isEmpty)
    var journal = Journal()
    let records = frames.map { SavedWindow(space: 1,id: $0.key,pid: 7,launch: Date(),frame: $0.value) }
    for record in records { journal.remember(record) }
    #expect(journal.resume(records, in: area, minimums: sizes)?.visible == [1,2])
}

@Test func ardiaPasskeyPopoutsFloatDuringLaunch() {
    var w = standard("com.ardia.browser")
    for width: CGFloat in [380, 480, 600] {
        w.size = CGSize(width: width, height: 570)
        for title: String? in [nil, "", "Ardia", "Bitwarden", "Bitwarden — Ardia"] {
            w.title = title
            #expect(WindowRules.classify(w).mode == .floating)
        }
    }
}

@Test func passkeyRuleLeavesRegularWindowsAlone() {
    var w = standard("com.ardia.browser")
    w.title = "Bitwarden"
    for size in [CGSize(width: 1260, height: 1394), CGSize(width: 480, height: 630),
                 CGSize(width: 800, height: 570)] {
        w.size = size
        #expect(WindowRules.classify(w).mode == .tiled)
    }
    w.size = CGSize(width: 480, height: 570)
    w.title = "Documentación"
    #expect(WindowRules.classify(w).mode == .tiled)
    var other = standard("com.google.Chrome")
    other.size = w.size
    other.title = "Bitwarden"
    #expect(WindowRules.classify(other).mode == .tiled)
}

@Test func customRulesSeparateWindowsWithinAnApp() {
    let app = WindowRule(bundle: "Test", mode: .tiling, width: 65)
    let panel = WindowRule(bundle: "test", scope: .dialog, mode: .tiling)
    let short = WindowRule(bundle: "test", scope: .title, text: "Cuenta", mode: .tiling)
    let long = WindowRule(bundle: "test", scope: .title, text: "Mi cuenta")
    var w = standard()
    #expect(WindowRules.classify(w, rules: [app]).initialWidth == 65)
    w.subrole = "AXDialog"
    #expect(WindowRules.classify(w, rules: [app]).mode == .floating)
    #expect(WindowRules.classify(w, rules: [panel]).mode == .tiled)
    w.title = "MI CUENTA personal"
    for rules in [[short, long, panel], [long, panel, short]] {
        #expect(WindowRules.classify(w, rules: rules).mode == .floating)
    }
    w.modal = true
    #expect(WindowRules.classify(w, rules: [panel]).mode == .floating)
    w.modal = false
    w.resizable = false
    #expect(WindowRules.classify(w, rules: [panel]).mode == .floating)
    w.child = true
    #expect(WindowRules.classify(w, rules: [panel]).mode == .ignored)
}

@Test func standardRulesPreservePasskeysAndSystemExclusions() {
    var w = standard(WindowRules.ardia)
    w.size = CGSize(width: 480, height: 570)
    let rule = WindowRule(bundle: w.bundle, mode: .tiling)
    #expect(WindowRules.classify(w, rules: [rule]).mode == .floating)
    w.size = CGSize(width: 900, height: 700)
    #expect(WindowRules.classify(w, rules: [rule]).mode == .tiled)
    w.fullscreen = true
    #expect(WindowRules.classify(w, rules: [rule]).mode == .ignored)
    let utility = standard("com.apple.calculator")
    #expect(WindowRules.classify(utility, rules: [rule]).mode == .floating)
    #expect(WindowRules.classify(utility, rules: [WindowRule(bundle: utility.bundle, mode: .tiling)]).mode == .tiled)
}

@Test func ruleConfigurationMigration() throws {
    var config = try JSONDecoder().decode(WorkspaceConfig.self, from: Data(
        #"{"modes":{"space":"tiling"},"gaps":{"top":8,"bottom":8,"left":8,"right":8,"inner":8}}"#.utf8))
    #expect(config.rules == nil)
    config.rules = [WindowRule(bundle: "test", scope: .title, text: "Editor", mode: .tiling, width: 40)]
    let data = try JSONEncoder().encode(config)
    #expect(try JSONDecoder().decode(WorkspaceConfig.self, from: data) == config)
    #expect(!WindowRule(bundle: "test", scope: .title, text: " ").valid)
    #expect(!WindowRule(bundle: "test", mode: .tiling, width: 101).valid)
}
