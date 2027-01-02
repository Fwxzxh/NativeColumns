import AppKit

final class ScratchpadButton: NSButton {
    static let maximumWidth: CGFloat = 224

    // AppKit's borderless button cell can expand the image to the full
    // button height. Lay out both elements inside the focus capsule instead.
    func configureTab(name: String, icon: NSImage?, compact: Bool) {
        let side: CGFloat = 22
        let gap: CGFloat = 6
        let inset: CGFloat = 13
        let label = NSTextField(labelWithString: name)
        label.font = font
        label.maximumNumberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.cell?.usesSingleLineMode = true
        let natural = label.intrinsicContentSize
        // Reserve the text cell’s drawing margins before enabling tail truncation.
        let textWidth = ceil(natural.width) + 5
        let width = compact ? 40 : min(Self.maximumWidth, textWidth + inset * 2 + side + gap)
        setFrameSize(CGSize(width: width, height: 36))
        let imageView = NSImageView(frame: CGRect(x: compact ? (width - side) / 2 : inset,
                                                  y: (bounds.height - side) / 2, width: side, height: side))
        imageView.image = icon
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.setAccessibilityElement(false)
        addSubview(imageView)
        guard !compact else { return }
        let x = imageView.frame.maxX + gap
        label.frame = CGRect(x: x, y: floor((bounds.height - natural.height) / 2),
                             width: width - inset - x, height: natural.height)
        label.setAccessibilityElement(false)
        addSubview(label)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    var perform: (() -> Void)?
    var moveTo: ((CGFloat) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let moveTo, let window, let parent = superview else {
            super.mouseDown(with: event)
            return
        }
        let start = frame
        let x = event.locationInWindow.x
        var dragging = false
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let dx = next.locationInWindow.x - x
            if abs(dx) > 5 { dragging = true }
            if dragging {
                layer?.zPosition = 2
                setFrameOrigin(NSPoint(x: max(0, min(parent.bounds.width - start.width, start.minX + dx)), y: start.minY))
            }
            if next.type == .leftMouseUp {
                frame = start
                layer?.zPosition = 0
                if dragging { moveTo(next.locationInWindow.x) }
                else if start.contains(parent.convert(next.locationInWindow, from: nil)) { performClick(nil) }
                break
            }
        }
    }
}

final class ScratchpadBar: NSPanel {
    enum Action {
        case select(pid_t), remove(pid_t), add(UInt32), move(pid_t, pid_t), arrange, hide, pin, favorite(String), terminal
    }
    var action: ((Action) -> Void)?
    var favorites: () -> [String] = { [] }
    private var pinned = false
    private var autoHideBar = true
    private let picker = ScratchpadPicker()
    var picking: Bool { picker.isVisible }
    private let row = NSView()
    private let marker = NSView()
    private var members: [NSRunningApplication] = []
    private var selected: pid_t?
    private var tabs: [ScratchpadButton] = []
    private var monitor: Any?
    private let idle = DeferredWork()
    private var tucked = false
    private var amount = 0.0
    private var animate = true
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = "NativeColumns · Scratchpad"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        level = .floating
        collectionBehavior = [.transient, .ignoresCycle, .canJoinAllSpaces]
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 24
            glass.contentView = row
            contentView = glass
        } else {
            let blur = NSVisualEffectView()
            blur.material = .popover
            blur.state = .active
            blur.wantsLayer = true
            blur.layer?.cornerRadius = 24
            blur.layer?.masksToBounds = true
            blur.addSubview(row)
            contentView = blur
        }
        row.wantsLayer = true
        marker.wantsLayer = true
        marker.layer?.cornerRadius = 18
        marker.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.24).cgColor
        row.addSubview(marker)
    }

    func visibility(_ value: Double) {
        amount = value
        if value == 0 {
            picker.closePicker()
            idle.cancel()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            orderOut(nil)
            selected = nil
        } else if !tucked {
            alphaValue = value
        }
    }

    func present(_ apps: [NSRunningApplication], active: pid_t?, animated: Bool,
                 pinned: Bool = false, autoHideBar: Bool = true) {
        guard let screen = NSScreen.screens.first else { return }
        animate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let area = screen.visibleFrame
        let rebuild = self.pinned != pinned || self.autoHideBar != autoHideBar || row.subviews.count == 1
            || members != apps || frame.midX != area.midX.rounded() || frame.maxY != area.maxY - 10
        self.pinned = pinned
        self.autoHideBar = autoHideBar
        members = apps
        if rebuild { build(in: area) }
        let changed = selected != active
        selected = active
        if let index = members.firstIndex(where: { $0.processIdentifier == active }), index < tabs.count {
            marker.isHidden = false
            let target = tabs[index].frame
            if animate && !rebuild && isVisible && !tucked && changed {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.11
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    marker.animator().frame = target
                }
            } else if rebuild || changed { marker.frame = target }
        } else { marker.isHidden = true }
        let opening = !isVisible
        if opening {
            tucked = false
            ignoresMouseEvents = false
            alphaValue = amount
            orderFrontRegardless()
        }
        if opening || changed || rebuild { reveal() }
    }

    private func reveal() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        setTucked(false)
        idle.cancel()
        guard !members.isEmpty, autoHideBar else { return }
        idle.schedule(after: .seconds(3)) { [weak self] in
            guard let self, isVisible else { return }
            if frame.insetBy(dx: -6, dy: -10).contains(NSEvent.mouseLocation) { reveal(); return }
            setTucked(true)
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                guard let self, frame.insetBy(dx: -6, dy: -10).contains(NSEvent.mouseLocation) else { return }
                reveal()
            }
        }
    }

    private func setTucked(_ hidden: Bool) {
        guard tucked != hidden else { return }
        tucked = hidden
        ignoresMouseEvents = hidden
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animate ? 0.11 : 0
            animator().alphaValue = hidden ? 0 : amount
        }
    }

    private func button(icon: NSImage? = nil, hint: String) -> ScratchpadButton {
        let b = ScratchpadButton(title: "", target: self, action: #selector(clicked(_:)))
        b.isBordered = false
        b.font = .systemFont(ofSize: 13, weight: .medium)
        b.image = icon
        b.imagePosition = .imageOnly
        b.imageScaling = .scaleProportionallyDown
        b.lineBreakMode = .byTruncatingTail
        b.toolTip = hint
        b.setAccessibilityLabel(hint)
        b.wantsLayer = true
        row.addSubview(b)
        return b
    }

    @objc private func clicked(_ sender: ScratchpadButton) { sender.perform?() }
    @objc private func chosen(_ item: NSMenuItem) {
        if let command = item.representedObject as? Action { action?(command) }
    }

    private func item(_ title: String, _ command: Action, icon: NSImage? = nil) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: #selector(chosen(_:)), keyEquivalent: "")
        entry.target = self
        entry.representedObject = command
        entry.image = icon
        return entry
    }

    private func icon(_ app: NSRunningApplication, size: CGFloat) -> NSImage? {
        let image = app.icon?.copy() as? NSImage
        image?.size = CGSize(width: size, height: size)
        return image
    }

    private func build(in area: CGRect) {
        row.subviews.filter { $0 !== marker }.forEach { $0.removeFromSuperview() }
        tabs.removeAll()
        var x: CGFloat = 6
        let compact = CGFloat(members.count) * (ScratchpadButton.maximumWidth + 4) > area.width - 180
        let limit = max(1, Int((area.width - 180) / 44))
        for app in members.prefix(limit) {
            let pid = app.processIdentifier
            let name = app.localizedName ?? "App"
            let b = button(hint: name)
            b.configureTab(name: name, icon: app.icon, compact: compact)
            b.setFrameOrigin(CGPoint(x: x, y: 6))
            b.perform = { [weak self] in self?.action?(.select(pid)) }
            b.moveTo = { [weak self] point in
                guard let self, let index = tabs.firstIndex(where: { $0.frame.maxX + 2 >= point }) ?? tabs.indices.last else { return }
                action?(.move(pid, members[index].processIdentifier))
            }
            let menu = NSMenu()
            menu.addItem(item("Retirar del scratchpad", .remove(pid)))
            b.menu = menu
            tabs.append(b)
            x += b.frame.width + 4
        }
        if members.isEmpty {
            let label = NSTextField(labelWithString: "Escritorio flotante")
            label.font = .systemFont(ofSize: 13, weight: .semibold)
            label.sizeToFit()
            label.setFrameOrigin(CGPoint(x: 18, y: round((48 - label.frame.height) / 2)))
            row.addSubview(label)
            x = label.frame.maxX + 10
        }
        let divider = NSBox(frame: CGRect(x: x + 2, y: 14, width: 1, height: 20))
        divider.boxType = .separator
        row.addSubview(divider)
        x += 8
        let tools = [("plus", "Añadir aplicación"),
                     (pinned ? "pin.fill" : "pin", pinned ? "Dejar de mantener abierto" : "Mantener abierto al cambiar de app"),
                     ("ellipsis", "Opciones del scratchpad"), ("xmark", "Ocultar scratchpad")]
        for (symbol, hint) in tools where symbol != "ellipsis" || !members.isEmpty {
            let b = button(icon: NSImage(systemSymbolName: symbol, accessibilityDescription: hint), hint: hint)
            b.frame = CGRect(x: x, y: 6, width: 34, height: 36)
            if symbol == "pin.fill" { b.contentTintColor = .controlAccentColor }
            b.perform = { [weak self, weak b] in
                guard let self, let b else { return }
                if symbol == "xmark" { action?(.hide); return }
                if symbol.hasPrefix("pin") { action?(.pin); return }
                idle.cancel()
                if symbol == "plus" { openAddMenu(); return }
                let menu = options()
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -5), in: b)
                if isVisible { reveal() }
            }
            x += 34
        }
        let width = ceil((x + 6) / 2) * 2
        setFrame(CGRect(x: area.midX.rounded() - width / 2, y: area.maxY - ScratchpadLayout.toolbarBottom, width: width, height: 48), display: true)
        row.frame = CGRect(origin: .zero, size: frame.size)
    }

    func openAddMenu() {
        guard isVisible, !picker.isVisible else { return }
        idle.cancel()
        picker.present(choices: addChoices()) { [weak self] choice in
            guard let self, isVisible else { return }
            reveal()
            if let choice { action?(choice) }
        }
    }

    func showError(_ message: String) {
        let menu = NSMenu()
        menu.addItem(withTitle: message, action: nil, keyEquivalent: "")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -5), in: row)
    }

    private func options() -> NSMenu {
        let menu = NSMenu()
        for app in members.dropFirst(tabs.count) {
            menu.addItem(item(app.localizedName ?? "App", .select(app.processIdentifier), icon: icon(app, size: 18)))
        }
        menu.addItem(item("Ordenar ventanas", .arrange))
        let remove = NSMenuItem(title: "Retirar del scratchpad", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for app in members {
            submenu.addItem(item(app.localizedName ?? "App", .remove(app.processIdentifier), icon: icon(app, size: 18)))
        }
        remove.submenu = submenu
        menu.addItem(remove)
        menu.addItem(.separator())
        menu.addItem(item("Ocultar scratchpad", .hide))
        return menu
    }

    private func addChoices() -> [ScratchpadChoice] {
        var choices: [ScratchpadChoice] = []
        var seen = Set(members.map(\.processIdentifier))
        for bundle in favorites() where !members.contains(where: { $0.bundleIdentifier == bundle }) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { continue }
            let image = NSWorkspace.shared.icon(forFile: url.path)
            choices.append(.init(name: url.deletingPathExtension().lastPathComponent, detail: "Favorita", icon: image, action: .favorite(bundle)))
        }
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]] ?? []
        for row in rows {
            guard row["kCGWindowLayer"] as? Int == 0, let pid = row["kCGWindowOwnerPID"] as? pid_t,
                  let id = row["kCGWindowNumber"] as? UInt32, !seen.contains(pid),
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  let ax = Window.elements(pid)[id],
                  attribute(ax, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { continue }
            seen.insert(pid)
            choices.append(.init(name: app.localizedName ?? "App", detail: "En este escritorio", icon: app.icon, action: .add(id)))
        }
        if members.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Scratchpad.bundle) {
            choices.append(.init(name: "Nueva terminal de Ghostty", detail: "Sesión independiente",
                                 icon: NSWorkspace.shared.icon(forFile: url.path), action: .terminal))
        }
        return choices
    }
}
