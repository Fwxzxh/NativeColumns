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
    for name in ["SystemPreferences", "iphonesimulator", "PhotoBooth", "Calculator", "ScreenSharing", "remotedesktop"] {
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
