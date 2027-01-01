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
    let terminal = ScratchpadLayout.Member(id: 1, size: CGSize(width: 1800, height: 680), flexible: true)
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
    #expect(controls.count == 5)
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

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func scratchpadEmptyDesktopRoutesKeyboardAndRestoresClickThrough() throws {
    _ = NSApplication.shared
    let shade = ScratchpadShade()
    let bar = ScratchpadBar()
    defer { shade.orderOut(nil); bar.visibility(0) }
    var adds = 0, closes = 0
    shade.onAdd = { adds += 1 }
    shade.onDismiss = { closes += 1 }
    shade.alphaValue = 0
    shade.show(below: nil, dim: 0.32)
    #expect(shade.empty && shade.canBecomeKey && !shade.ignoresMouseEvents)
    #expect(shade.level.rawValue > NSWindow.Level.normal.rawValue && shade.level.rawValue < bar.level.rawValue)
    #expect(shade.frame == NSScreen.screens.first?.visibleFrame)
    #expect(abs(shade.backgroundColor.alphaComponent - 0.32) < 0.001)
    for code: UInt16 in [36, 53] {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: shade.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
        shade.sendEvent(event)
    }
    #expect(adds == 1 && closes == 1)
    bar.visibility(1)
    bar.present([], active: nil, animated: false)
    #expect(bar.isVisible && !bar.canBecomeKey)
    #expect(bar.frame.width > 200)
    shade.show(below: UInt32(bar.windowNumber), dim: 0.5)
    #expect(shade.level == .normal)
    #expect(!shade.empty && !shade.canBecomeKey && shade.ignoresMouseEvents)
    #expect(shade.backgroundColor.alphaComponent == 0.5)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func scratchpadEmptyInstantShowAndHidePublishVisibility() throws {
    _ = NSApplication.shared
    let motion = ScratchpadMotion()
    defer { motion.dismissShade() }
    var visibility: [Double] = []
    motion.onVisibility = { visibility.append($0) }
    motion.animate([], in: .zero, opening: true, speed: 0)
    motion.showShade(below: nil)
    #expect(motion.shadeVisible && visibility.last == 1)
    motion.animate([], in: .zero, opening: false, speed: 0)
    #expect(!motion.shadeVisible && visibility.last == 0)
}

@MainActor @Test func scratchpadPickerNavigationAndSearch() {
    let model = ScratchpadSelection([
        .init(name: "Notas", detail: "", icon: nil, action: .add(10)),
        .init(name: "Música", detail: "", icon: nil, action: .add(11))
    ])
    model.move(-1)
    #expect(model.selected == 1)
    model.move(1)
    #expect(model.selected == 0)
    model.move(1)
    model.query = "mus"
    #expect(model.selected == 0)
    #expect(model.results.map(\.name) == ["Música"])
    guard case .add(11) = model.current else { Issue.record("Wrong application"); return }
    model.query = "zz"
    model.move(-1)
    #expect(model.current == nil)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func scratchpadPickerRoutesKeys() throws {
    _ = NSApplication.shared
    let picker = ScratchpadPicker()
    defer { picker.closePicker() }
    func send(_ code: UInt16, repeated: Bool = false) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: picker.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: repeated, keyCode: code))
        picker.sendEvent(event)
    }
    var actions: [ScratchpadBar.Action?] = []
    picker.present(choices: [
        .init(name: "A", detail: "", icon: nil, action: .add(1)),
        .init(name: "B", detail: "", icon: nil, action: .add(2))
    ]) { actions.append($0) }
    try send(125)
    try send(36, repeated: true)
    #expect(actions.isEmpty)
    try send(36)
    #expect(!picker.isVisible && actions.count == 1)
    guard case .add(2) = actions.first ?? nil else { Issue.record("Wrong row"); return }
    picker.present(choices: []) { actions.append($0) }
    try send(53)
    #expect(!picker.isVisible && actions.count == 2 && actions[1] == nil)
}

@MainActor @Test func scratchpadPickerKeepsSelectionUnderStationaryPointer() {
    let model = ScratchpadSelection([
        .init(name: "Notas", detail: "", icon: nil, action: .add(10)),
        .init(name: "Música", detail: "", icon: nil, action: .add(11))
    ])
    model.hover(0, at: .zero)
    model.move(1)
    model.hover(0, at: .zero)
    #expect(model.selected == 1)
    model.hover(0, at: CGPoint(x: 5, y: 10))
    #expect(model.selected == 0)
    model.query = "  mus "
    #expect(model.results.map(\.name) == ["Música"])
}

@Test func scratchpadFittingOnlyChangesOverflowingAxes() throws {
    let area = CGRect(x: 30, y: 42, width: 1440, height: 900)
    let box = ScratchpadLayout.contentArea(area)
    #expect(box == CGRect(x: 48, y: 112, width: 1404, height: 812))
    for size in [area.size, CGSize(width: 1420, height: 500), CGSize(width: 720, height: 880),
                 CGSize(width: 630, height: 480)] {
        let member = ScratchpadLayout.Member(id: 1, size: size, flexible: true)
        let frame = try #require(ScratchpadLayout.frames([member], in: area)[1])
        #expect(box.contains(frame))
        #expect(frame.width == min(size.width, box.width))
        #expect(frame.height == min(size.height, box.height))
    }
}

@Test func scratchpadExistingAndFixedSizesSurviveAddingAndReorderingWhenTheyFit() throws {
    let area = CGRect(x: 0, y: 25, width: 1800, height: 1000)
    let manual = ScratchpadLayout.Member(id: 1, size: CGSize(width: 1000, height: 850), flexible: false)
    let added = ScratchpadLayout.Member(id: 2, size: CGSize(width: 720, height: 500), flexible: true)
    for group in [[manual, added], [added, manual]] {
        let frames = ScratchpadLayout.frames(group, in: area)
        #expect(frames[1]?.size == manual.size)
        #expect(frames[2]?.size == added.size)
    }
}

@Test func scratchpadFocusChecksTheWindowAndRespectsSwitchingApps() {
    func retry(_ front: pid_t?, _ window: UInt32?) -> Bool {
        Scratchpad.retryFocus(target: 2, id: 20, source: 1, front: front, focused: window)
    }
    #expect(retry(1, 10))
    #expect(retry(nil, nil))
    #expect(retry(2, nil))
    #expect(retry(2, 21))
    #expect(!retry(2, 20))
    #expect(!retry(3, 30))
}

@Test func scratchpadNavigationUsesPositionAndPreviousFocus() {
    let items = [(1,0,0), (2,600,0), (3,0,400), (4,600,400)].map { pid,x,y in
        ScratchpadNavigation.Item(pid: pid_t(pid), frame: CGRect(x:x, y:y, width:500, height:300))
    }
    func target(_ command: Command, _ from: pid_t) -> pid_t? {
        ScratchpadNavigation.target(command, from: from, previous: 3, items: items)
    }
    #expect(target(.left, 1) == nil)
    #expect(target(.right, 1) == 2)
    #expect(target(.down, 1) == 3)
    #expect(target(.up, 4) == 2)
    #expect(target(.left, 4) == 3)
    #expect(target(.previous, 2) == 3)
    #expect(target(.firstColumn, 4) == 1)
    #expect(target(.lastColumn, 2) == 4)
    #expect(target(.swapUp, 3) == 1)
    #expect(target(.moveRight, 2) == 3)
    #expect(target(.balance, 1) == nil)
}

@Test func scratchpadNavigationHandlesOverlappingWindows() {
    let items = [1,2,3].map { ScratchpadNavigation.Item(pid: pid_t($0), frame: CGRect(x:10,y:20,width:400,height:300)) }
    #expect(ScratchpadNavigation.target(.right, from: 1, previous: nil, items: items) == 2)
    #expect(ScratchpadNavigation.target(.left, from: 3, previous: nil, items: items) == 2)
    #expect(ScratchpadNavigation.target(.previous, from: 3, previous: 9, items: items) == nil)
}

@MainActor @Test func scratchpadArrowRegistrationFollowsDesktopOverridesAndRestoresScope() throws {
    let override = try Shortcut(command: .left, binding: "alt+h")
    var receivedOverride = false
    let registry = HotkeyRegistry { chord, _ in
        if chord == override.chord { receivedOverride = true }
        return { true }
    }
    var resolved = Set<Command>()
    _ = registry.updateNavigation(true, scratchpad: true, reserved: []) { key in
        resolved.insert(key.command)
        return key.command == .left ? override : key
    }
    #expect(receivedOverride)
    #expect(resolved == ScratchpadNavigation.commands)
    #expect(registry.contains(.previous) && !registry.contains(.balance))
    _ = registry.updateNavigation(true, reserved: [], resolve: { $0 })
    #expect(registry.contains(.balance))
    _ = registry.updateNavigation(true, scratchpad: true, reserved: [], resolve: { $0 })
    #expect(!registry.contains(.balance) && registry.contains(.right))
    _ = registry.updateNavigation(false, reserved: [], resolve: { $0 })
    #expect(registry.count == 0)
}

@Test func scratchpadPairSeparatesCenteredAppsAndNavigatesBothWays() throws {
    let area = CGRect(x: 0, y: 38, width: 1920, height: 1205)
    let a = CGRect(x: 290, y: 108, width: 1340, height: 1111)
    let b = CGRect(x: 489, y: 108, width: 942, height: 1117)
    #expect(ScratchpadNavigation.stacked(a, b))
    let frames = ScratchpadLayout.frames([.init(id: 1, size: a.size, flexible: true),
                                          .init(id: 2, size: b.size, flexible: true)], in: area)
    let left = try #require(frames[1]), right = try #require(frames[2])
    #expect(left.height == a.height && right.height == b.height)
    #expect(left.width > right.width)
    #expect(left.maxX + 18 == right.minX)
    #expect(!ScratchpadNavigation.stacked(left, right))
    for (first, second) in [(a,b), (left,right)] {
        let items = [ScratchpadNavigation.Item(pid: 1, frame: first), .init(pid: 2, frame: second)]
        #expect(ScratchpadNavigation.target(.left, from: 2, previous: nil, items: items) == 1)
        #expect(ScratchpadNavigation.target(.right, from: 1, previous: nil, items: items) == 2)
    }
}

@Test func scratchpadPairWrapsOnlyWhenMinimumWidthsRequireIt() throws {
    let item = CGSize(width: 720, height: 700)
    let frames = ScratchpadLayout.frames([.init(id: 1, size: item, flexible: true),
                                          .init(id: 2, size: item, flexible: true)],
                                         in: CGRect(x: 0, y: 25, width: 800, height: 900))
    let a = try #require(frames[1]), b = try #require(frames[2])
    #expect(a.maxY + 18 == b.minY)
    #expect(a.width == item.width && b.width == item.width)
}
