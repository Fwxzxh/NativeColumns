import Columns
import AppKit
import Testing
@testable import Preview

@Test func scratchpadOnlyRecognizesMarkedGhosttyWindows() {
    let title = Scratchpad.prefix + "42"
    #expect(Scratchpad.identifies(bundle: "com.mitchellh.ghostty", title: title))
    #expect(!Scratchpad.identifies(bundle: "com.apple.terminal", title: title))
    #expect(!Scratchpad.identifies(bundle: Scratchpad.bundle, title: "fish"))
    #expect(!Scratchpad.identifies(bundle: Scratchpad.bundle, title: title + " editor"))
    #expect(!Scratchpad.identifies(bundle: Scratchpad.bundle, title: nil))
}

@Test func scratchpadFitsInsideVisibleArea() {
    for area in [CGRect(x: 0, y: 43, width: 1800, height: 1114), CGRect(x: 40, y: 28, width: 990, height: 712)] {
        let frame = Scratchpad.initialFrame(area)
        #expect(area.contains(frame))
        #expect(abs(frame.midX - area.midX) <= 1)
        #expect(abs(frame.midY - area.midY) <= 1)
    }
}

@Test func scratchpadGlobalShortcutIsUnique() {
    let matches = Shortcut.all.filter { $0.binding == "ctrl+alt+s" }
    #expect(matches.map(\.command) == [.scratchpad])
    #expect(Shortcut.global.contains { $0.command == .scratchpad })
}

@Test func scratchpadRejectsWindowsSpreadAcrossSpaces() {
    #expect(Scratchpad.canShare(origin: 5, windows: [[5], [5]]))
    #expect(!Scratchpad.canShare(origin: 5, windows: [[5], [6]]))
    #expect(!Scratchpad.canShare(origin: 5, windows: [[5, 6]]))
    #expect(!Scratchpad.canShare(origin: 5, windows: []))
    #expect(!Scratchpad.canShare(origin: 5, windows: [[]]))
}

@Test func scratchpadBindingsDispatchSeparateActions() {
    let commands = Shortcut.global.filter { Scratchpad.request(for: $0.command) != nil }
    #expect(commands.count == 4)
    #expect(Set(commands.map(\.binding)) == ["ctrl+alt+s", "ctrl+alt+shift+s", "ctrl+alt+n", "ctrl+alt+r"])
    #expect(Scratchpad.request(for: .scratchpadNext) == .next)
    #expect(Scratchpad.request(for: .scratchpadAssign) == .assign)
    #expect(Scratchpad.request(for: .scratchpad) == .toggle)
}

@Test func scratchpadAutoHideRequiresStableFocusInAnotherApp() {
    #expect(Scratchpad.shouldHide(owner: 1, activated: 2, front: 2, active: false, hidden: false))
    #expect(!Scratchpad.shouldHide(owner: 1, activated: 1, front: 1, active: false, hidden: false))
    #expect(!Scratchpad.shouldHide(owner: 1, activated: 2, front: 1, active: false, hidden: false))
    #expect(!Scratchpad.shouldHide(owner: 1, activated: 2, front: nil, active: false, hidden: false))
    #expect(!Scratchpad.shouldHide(owner: 1, activated: 2, front: 2, active: true, hidden: false))
    #expect(!Scratchpad.shouldHide(owner: 1, activated: 2, front: 2, active: false, hidden: true))
}

@Test func phoneKeepsItsSizeBesideTerminal() throws {
    let phone = ScratchpadLayout.Member(id: 2, size: CGSize(width: 441, height: 970), flexible: false)
    let terminal = ScratchpadLayout.Member(id: 1, size: CGSize(width: 1100, height: 680), flexible: true)
    for width in [1800, 1300] {
        let area = CGRect(x: 0, y: 43, width: width, height: 1114)
        let reversed = ScratchpadLayout.frames([phone, terminal], in: area)
        #expect(reversed[2]?.size == phone.size)
        #expect(try #require(reversed[2]).maxX + 18 == #require(reversed[1]).minX)
        let frames = ScratchpadLayout.frames([terminal, phone], in: area)
        let left = try #require(frames[1])
        let right = try #require(frames[2])
        #expect(right.size == phone.size)
        #expect(left.maxX + 18 == right.minX)
        #expect(area.contains(left) && area.contains(right))
        #expect(left.midY == right.midY)
    }
}

@Test func fixedScratchpadWindowsWrapWithoutStretching() throws {
    let size = CGSize(width: 500, height: 300)
    let members = [1, 2].map { ScratchpadLayout.Member(id: UInt32($0), size: size, flexible: false) }
    let frames = ScratchpadLayout.frames(members, in: CGRect(x: 0, y: 0, width: 900, height: 800))
    let a = try #require(frames[1])
    let b = try #require(frames[2])
    #expect(a.size == size && b.size == size)
    #expect(a.maxY + 18 == b.minY)
}

@Test func scratchpadReversesFromCurrentProgressWithoutOvershoot() {
    let entrance = ScratchpadTransition(from: 0, opening: true)
    let mid = entrance.value(at: 0.4)
    #expect(mid > 0.4 && mid < 1)
    let exit = ScratchpadTransition(from: mid, opening: false)
    #expect(exit.value(at: 0) == mid)
    #expect(exit.value(at: 0.5) > mid / 2)
    #expect(exit.value(at: 1.1) == 0)
    let reopen = ScratchpadTransition(from: exit.value(at: 0.5), opening: true)
    #expect(reopen.value(at: 0) == exit.value(at: 0.5))
    #expect(reopen.value(at: 1) == 1)
}

@Test func scratchpadTravelUsesSharedClearance() {
    let area = CGRect(x: 0, y: 40, width: 1800, height: 1100)
    let terminal = CGRect(x: 100, y: 200, width: 1100, height: 680)
    let phone = CGRect(x: 1239, y: 164, width: 441, height: 970)
    #expect(ScratchpadTransition.travel([terminal], in: area) == 22)
    #expect(ScratchpadTransition.travel([terminal, phone], in: area) == 6)
    #expect(ScratchpadTransition.travel([terminal, phone.offsetBy(dx: 0, dy: 10)], in: area) == 0)
}

@Test func scratchpadHighRefreshUsesSharedWholePointSteps() {
    let transition = ScratchpadTransition(from: 0, opening: true)
    let offsets = (0...28).map { frame in
        ScratchpadTransition.offset(distance: 22, amount: transition.value(at: Double(frame) / 28))
    }
    #expect(offsets.first == 22)
    #expect(offsets.last == 0)
    #expect(offsets == offsets.sorted(by: >))
    #expect(Set(offsets).count >= 20)
    #expect(offsets.allSatisfy { $0 == $0.rounded() })
}

@Test func scratchpadExitMirrorsEntranceAtEveryRefresh() {
    let entrance = ScratchpadTransition(from: 0, opening: true)
    let exit = ScratchpadTransition(from: 1, opening: false)
    for speed in [0.5, 1.0, 1.5] {
        #expect(entrance.duration(speed: speed) == exit.duration(speed: speed))
        for hz in [60, 120, 144] {
            let frames = Int((Double(hz) * exit.duration(speed: speed)).rounded())
            for frame in 0...frames {
                let t = Double(frame) / Double(frames)
                #expect(abs(exit.value(at: t) - entrance.value(at: 1 - t)) < 1e-12)
            }
        }
    }
}

@MainActor @Test func scratchpadBarKeepsFocusAndRoutesClicks() throws {
    _ = NSApplication.shared
    let bar = ScratchpadBar()
    defer { bar.visibility(0) }
    let app = NSRunningApplication.current
    var selected: pid_t?
    bar.action = { if case .select(let pid) = $0 { selected = pid } }
    bar.visibility(1)
    bar.present([app], active: app.processIdentifier, animated: false)
    #expect(!bar.canBecomeKey && !bar.canBecomeMain)
    #expect(bar.isVisible)
    #expect(bar.frame.height == 48)
    let content = try #require(bar.contentView)
    content.layoutSubtreeIfNeeded()
    func buttons(_ view: NSView) -> [NSButton] {
        if let button = view as? NSButton { return [button] }
        return view.subviews.flatMap { buttons($0) }
    }
    let controls = buttons(content)
    #expect(controls.count == 3)
    let first = try #require(controls.first)
    #expect(content.bounds.contains(first.convert(first.bounds, to: content)))
    first.performClick(nil)
    #expect(selected == app.processIdentifier)
    bar.visibility(0)
    #expect(!bar.isVisible)
}

@MainActor @Test func scratchpadTabContentsStayInsideFocusCapsule() throws {
    _ = NSApplication.shared
    for name in ["Ghostty", "Duplicación del iPhone", String(repeating: "W", count: 80)] {
        for compact in [false, true] {
            let button = ScratchpadButton(title: "", target: nil, action: nil)
            button.font = .systemFont(ofSize: 13, weight: .medium)
            button.configureTab(name: name, icon: NSImage(size: CGSize(width: 512, height: 512)), compact: compact)
            let image = try #require(button.subviews.compactMap { $0 as? NSImageView }.first)
            #expect(image.frame.size == CGSize(width: 22, height: 22))
            #expect(image.frame.midY == button.bounds.midY)
            let label = button.subviews.compactMap { $0 as? NSTextField }.first
            if compact {
                #expect(label == nil)
                #expect(image.frame.midX == button.bounds.midX)
            } else {
                let text = try #require(label)
                #expect(image.frame.minX == 13)
                #expect(text.frame.minX - image.frame.maxX == 6)
                #expect(button.bounds.maxX - text.frame.maxX == 13)
                #expect(button.bounds.insetBy(dx: 0, dy: 6).contains(text.frame))
                if name.count < 30 { #expect(text.frame.width >= text.intrinsicContentSize.width + 5) }
                else { #expect(button.bounds.width == ScratchpadButton.maximumWidth) }
            }
        }
    }
}
