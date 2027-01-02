import AppKit
import Columns

enum MenuSlide: Equatable {
    case fromRight, fromLeft

    init?(previous: SpaceInfo?, current: SpaceInfo?) {
        guard let previous, let current, previous.id != current.id,
              previous.number != current.number else { return nil }
        self = current.number > previous.number ? .fromRight : .fromLeft
    }

    static let rapidKey = "NativeColumns.rapidSpace"

    // The button already displays the current Space. Add a small directional
    // offset to it without retaining or replaying the previous bitmap.
    func rapidAnimation() -> CAAnimationGroup {
        let shift = CABasicAnimation(keyPath: "transform.translation.x")
        shift.fromValue = self == .fromRight ? 4.0 : -4.0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = -0.32
        let group = CAAnimationGroup()
        group.duration = 0.14
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        for part in [shift, fade] {
            part.isAdditive = true
            part.toValue = 0.0
            part.duration = group.duration
        }
        group.animations = [shift, fade]
        return group
    }

    static func duration(style: MotionStyle, speed: Double) -> Double {
        (style == .smooth ? 0.38 : 0.35) / min(1.5, max(0.5, speed))
    }

    static func curve(style: MotionStyle, floating: Bool) -> CAMediaTimingFunction? {
        guard let curve = style.layerCurve else { return nil }
        if floating { return CAMediaTimingFunction(controlPoints: 0.34, 0, 0.25, 1) }
        return style == .native ? CAMediaTimingFunction(controlPoints: 0.26, 0.32, 0.22, 1) : curve
    }
}


struct MenuMotion {
    var timing = MenuTiming()
    var diagramMS = 380.0
    var numberMS = 390.0
    var depth = 0.10
    var braking = 0.29
    var landingBraking = 0.34
    var unified = true
    var landingOnly = true
}

// Each track clips its own part of the same native bitmap. This keeps the
// resting baseline and the viewport marker without redrawing the text.
@MainActor private final class MenuTrack {
    let layer = CALayer()
    private let vertical: Bool
    private var cards: [UInt64: CALayer] = [:]

    init(vertical: Bool) {
        self.vertical = vertical
        layer.masksToBounds = true
        layer.name = vertical ? "number" : "diagram"
    }

    func clear() {
        layer.sublayers = nil
        cards.removeAll()
    }

    func refresh(_ id: UInt64, with fresh: CALayer, recenter: Bool = true) {
        guard let card = cards[id] else { return }
        card.contents = fresh.contents
        card.contentsRect = fresh.contentsRect
        card.bounds = fresh.bounds
        if recenter { card.position = CGPoint(x: layer.bounds.midX, y: layer.bounds.midY) }
    }

    func slide(from previous: UInt64, to current: UInt64, old: CALayer?, fresh: CALayer,
               direction: MenuSlide, duration: Double, curve: CAMediaTimingFunction, depth: CGFloat, unified: Bool = false) {
        let center = CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
        let axis: WritableKeyPath<CGPoint, CGFloat> = vertical ? \.y : \.x
        let extent = vertical ? layer.bounds.height : layer.bounds.width
        let sign: CGFloat = direction == .fromRight ? 1 : -1
        if let old {
            old.position = center
            layer.addSublayer(old)
            cards[previous] = old
        }
        let reversing = cards[current] != nil
        for (id, card) in cards {
            if let shown = card.presentation() {
                card.position = shown.position
                card.transform = shown.transform
                card.opacity = shown.opacity
            }
            card.removeAllAnimations()
            if id != current && !(reversing && id == previous) && !layer.bounds.intersects(card.frame) {
                card.removeFromSuperlayer()
                cards[id] = nil
            }
        }
        if reversing {
            refresh(current, with: fresh, recenter: false)
        } else {
            let edge = cards.values.reduce(extent / 2) { result, card in
                let half = (vertical ? extent : card.bounds.width) / 2
                return max(result, (card.position[keyPath: axis] - center[keyPath: axis]) * sign + half)
            }
            fresh.position = center
            fresh.position[keyPath: axis] += sign * (edge + extent / 2)
            let start = 1 - depth * 0.4
            fresh.setAffineTransform(CGAffineTransform(scaleX: start, y: start))
            layer.addSublayer(fresh)
            cards[current] = fresh
        }
        guard let target = cards[current] else { return }
        let distance = target.position[keyPath: axis] - center[keyPath: axis]
        let continuing = old == nil && abs(distance) > extent
        let movement = continuing ? CAMediaTimingFunction(controlPoints: 0.24, 0.48, 0.30, 1) : curve
        for (id, card) in cards {
            let incoming = id == current
            let shift = CABasicAnimation(keyPath: vertical ? "position.y" : "position.x")
            shift.fromValue = card.position[keyPath: axis]
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = card.transform.m11
            let alpha = CABasicAnimation(keyPath: "opacity")
            alpha.fromValue = card.opacity
            card.position[keyPath: axis] -= distance
            if vertical { card.position.x = center.x }
            let factor = incoming ? 1 : 1 - depth
            card.setAffineTransform(CGAffineTransform(scaleX: factor, y: factor))
            card.opacity = incoming || unified ? 1 : 0.76
            for animation in unified ? [shift] : [shift, scale, alpha] {
                animation.duration = duration
                animation.timingFunction = movement
                card.add(animation, forKey: animation.keyPath)
            }
        }
    }
}

@MainActor private struct MenuFrame {
    let size: CGSize
    let diagram: CALayer
    let number: CALayer?

    init(image: CGImage, size: CGSize, split: CGFloat) {
        self.size = size
        func part(_ x: CGFloat, _ width: CGFloat) -> CALayer {
            let card = CALayer()
            card.bounds = CGRect(x: 0, y: 0, width: width, height: size.height)
            card.contents = image
            card.contentsRect = CGRect(x: x / size.width, y: 0, width: width / size.width, height: 1)
            return card
        }
        number = split > 0 ? part(0, split) : nil
        diagram = part(split, size.width - split)
    }
}

@MainActor final class MenuAnimator {
    private let viewport = CALayer()
    private let scratchpad = CALayer()
    private let focusMotion = MenuIndicatorMotion()
    func scrollEnded() { focusMotion.settled() }

    private var scratchpadIcon: NSImage?
    private var scratchpadEmpty: Bool?

    func setScratchpadVisibility(_ amount: Double, on button: NSStatusBarButton, empty: Bool = true) {
        guard let parent = button.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard amount > 0 else {
            if scratchpadIcon != nil { button.image = image }
            scratchpadIcon = nil
            scratchpadEmpty = nil
            scratchpad.removeFromSuperlayer()
            return
        }
        if scratchpadEmpty != empty {
            focusMotion.cancel()
            if viewport.superlayer != nil { stop(button) }
            parent.removeAnimation(forKey: MenuSlide.rapidKey)
            scratchpadEmpty = empty
            let name = empty ? "square.stack.3d.up" : "square.stack.3d.up.fill"
            scratchpadIcon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
            button.image = scratchpadIcon
        }
        if scratchpad.superlayer == nil {
            scratchpad.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.27).cgColor
            scratchpad.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.65).cgColor
            scratchpad.borderWidth = 1
            scratchpad.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            parent.addSublayer(scratchpad)
        }
        scratchpad.frame = parent.bounds.insetBy(dx: 7 - 4 * amount, dy: 2)
        scratchpad.cornerRadius = scratchpad.bounds.height / 2
        scratchpad.opacity = Float(amount)
    }

    private let diagram = MenuTrack(vertical: false)
    private let number = MenuTrack(vertical: true)
    var motion = MenuMotion()

    init() {
        viewport.masksToBounds = true
        viewport.addSublayer(diagram.layer)
        viewport.addSublayer(number.layer)
    }

    private func arrange(_ frame: MenuFrame, parent: CALayer) {
        if motion.unified {
            viewport.frame = parent.bounds
            diagram.layer.frame = viewport.bounds
            number.clear()
            return
        }
        viewport.frame = parent.bounds.insetBy(dx: (parent.bounds.width - frame.size.width) / 2, dy: 0)
        let w = frame.number?.bounds.width ?? 0
        diagram.layer.frame = frame.diagram.bounds.offsetBy(dx: w, dy: 0)
        // Clip the roll to the central 16 points, preserving the native baseline.
        let inset = max(0, floor((frame.size.height - 16) / 2))
        number.layer.frame = CGRect(x: 0, y: inset, width: w,
                                    height: frame.size.height - 2 * inset)
        if frame.number == nil { number.clear() }
    }

    private weak var incomingDiagram: CALayer?
    private let incomingFocus = MenuIndicatorMotion()
    private var focusDeadline: CFTimeInterval = 0

    private func finishSlide(_ button: NSStatusBarButton, token: Int) {
        guard generation == token else { return }
        let remaining = focusDeadline - CACurrentMediaTime()
        guard remaining > 0 else { stop(button); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining) { [weak self, weak button] in
            if let button { self?.finishSlide(button, token: token) }
        }
    }

    private var generation = 0
    private var pendingLanding: (space: UInt64, start: () -> Void)?

    // Invalidate retries immediately, but keep AppKit work out of the key tap.
    func supersedePendingLanding(_ button: NSStatusBarButton) {
        guard let incomingDiagram, incomingDiagram.animation(forKey: "position.x") == nil else { return }
        pendingLanding = nil
        generation += 1
        let token = generation
        DispatchQueue.main.async { [weak self, weak button] in
            guard let self, let button, self.generation == token else { return }
            self.settleSpaceChange(button)
        }
    }

    func confirmLanding(on space: UInt64) {
        guard let pendingLanding, pendingLanding.space == space else { return }
        self.pendingLanding = nil
        pendingLanding.start()
    }

    // Mission Control can hide the status window and keep the main thread
    // busy after the Space notification. Start the clock only once we can draw.
    private func presentLanding(_ token: Int, in window: NSWindow?, earliest: CFTimeInterval,
                                wasVisible: Bool = false, start: @escaping @MainActor () -> Void) {
        guard generation == token else { return }
        let now = CACurrentMediaTime()
        let hidden = window?.occlusionState.contains(.visible) == false
        // Occlusion notifications can trail the Space change. Recheck on
        // the next refresh before starting either animation's clock.
        let ready = now >= earliest && !hidden
        // Even after a late wake, allow queued shortcuts to supersede this
        // landing before the first visible frame. Bound hidden-window retries.
        if now < earliest || (ready && !wasVisible) || (hidden && now < earliest + 0.5) {
            let delay = now < earliest ? earliest - now : 1.0 / 60
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak window] in
                self?.presentLanding(token, in: window, earliest: earliest, wasVisible: ready, start: start)
            }
            return
        }
        start()
        CATransaction.flush()
    }

    private(set) var image: NSImage?
    private(set) var title = ""

    // NSStatusBarButton still draws its content when isTransparent is set.
    // Reserve the complete cell width with an empty image until the slide ends.
    private func blank(_ button: NSStatusBarButton) {
        let size = button.intrinsicContentSize
        button.title = ""
        button.image = NSImage(size: size, flipped: false) { _ in true }
    }

    var spaceChangeActive: Bool { viewport.superlayer != nil }

    func settleSpaceChange(_ button: NSStatusBarButton) {
        guard viewport.superlayer != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stop(button)
        CATransaction.commit()
    }

    private func stop(_ button: NSStatusBarButton) {
        incomingFocus.cancel()
        incomingDiagram = nil
        focusDeadline = 0
        pendingLanding = nil
        generation += 1
        viewport.removeFromSuperlayer()
        diagram.clear()
        number.clear()
        button.image = image
        button.title = title
    }

    private func snapshot(_ button: NSStatusBarButton, splitNumber: Bool = false) -> MenuFrame? {
        // Let AppKit render the cell in the same flipped coordinates, backing
        // scale and text baseline it uses at rest. Exclude the hit padding.
        button.window?.contentView?.layoutSubtreeIfNeeded()
        let width = button.intrinsicContentSize.width
        let bounds = button.bounds.insetBy(dx: (button.bounds.width - width) / 2, dy: 0)
        guard width > 0, bounds.height > 0,
              let bitmap = button.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        let hidden = viewport.isHidden
        viewport.isHidden = true
        // Keep the global indicator out of the per-Space slide snapshots.
        scratchpad.isHidden = true
        button.cacheDisplay(in: bounds, to: bitmap)
        scratchpad.isHidden = false
        viewport.isHidden = hidden
        guard let image = bitmap.cgImage else { return nil }
        // The native image has an inset even inside the intrinsic cell width.
        // Split the gap between the leading digits and the first column.
        var split: CGFloat = 0
        if splitNumber || !motion.unified, !button.title.isEmpty, let cell = button.cell {
            let text = cell.titleRect(forBounds: button.bounds)
            let icon = cell.imageRect(forBounds: button.bounds)
            guard text.width > 0, text.maxX <= icon.minX else { return nil }
            split = (text.maxX + icon.minX) / 2 - bounds.minX
            guard split > 0, split < width else { return nil }
        }
        return MenuFrame(image: image, size: bounds.size, split: split)
    }

    func update(_ button: NSStatusBarButton, image: NSImage?, title: String,
                previous: SpaceInfo?, current: SpaceInfo?, layoutChanged: Bool,
                style: MotionStyle, speed: Double, reduceMotion: Bool, floating: Bool,
                arrival: CFTimeInterval? = nil, pace: MenuPace = .full, fromGlyph: MenuGlyph? = nil,
                toGlyph: MenuGlyph? = nil, scrollTiming: Timing? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let direction = MenuSlide(previous: previous, current: current)
        let parent = button.layer
        let animate = !reduceMotion && style != .instant && parent != nil
        if direction != nil || !animate { parent?.removeAnimation(forKey: MenuSlide.rapidKey) }
        let old = pace != .short && !(motion.unified && motion.landingOnly) && animate && direction != nil && viewport.superlayer == nil ? snapshot(button) : nil
        let previousImage = self.image
        let previousTitle = self.title
        let visibilityChanged = self.title.isEmpty != title.isEmpty
        self.image = image
        self.title = title
        if animate, !layoutChanged, previous != nil, previous?.id == current?.id,
           previousTitle == title, viewport.superlayer == nil, scratchpadIcon == nil,
           let fromGlyph, let toGlyph, fromGlyph.compact == toGlyph.compact,
           let image, focusMotion.move(button, from: fromGlyph, to: toGlyph, final: image,
                                      timing: scrollTiming ?? Timing(style: style, speed: speed, distance: 360),
                                      following: scrollTiming != nil) {
            return
        }
        focusMotion.cancel()
        if let scratchpadIcon {
            button.image = scratchpadIcon
            button.title = title
            return
        }
        if pace == .short, let direction {
            parent?.removeAnimation(forKey: kCATransition)
            stop(button)
            if animate, let parent {
                let animation = direction.rapidAnimation()
                animation.beginTime = parent.convertTime(CACurrentMediaTime(), from: nil)
                parent.add(animation, forKey: MenuSlide.rapidKey)
            }
            return
        }
        // Refresh the incoming bitmap without restarting its motion or the roll.
        if motion.unified, animate, !visibilityChanged, viewport.superlayer != nil,
           let current, previous?.id == current.id {
            if let incomingDiagram, previousTitle == title, previousImage?.size == image?.size {
                button.image = image
                button.title = title
                // Space reconciliation can change the predicted focus. Only
                // animate an actual column move inside the incoming diagram.
                if !layoutChanged, let scrollTiming, let fromGlyph, let toGlyph, let image,
                   fromGlyph.compact == toGlyph.compact,
                   incomingFocus.move(button, from: fromGlyph, to: toGlyph, final: image,
                                      timing: scrollTiming, following: true, inside: incomingDiagram) {
                    focusDeadline = CACurrentMediaTime() + scrollTiming.duration
                } else {
                    incomingFocus.cancel()
                    focusDeadline = 0
                }
                if let updated = snapshot(button, splitNumber: true),
                   updated.diagram.bounds == incomingDiagram.bounds {
                    incomingDiagram.contents = updated.diagram.contents
                    incomingDiagram.contentsRect = updated.diagram.contentsRect
                }
                blank(button)
            }
            return
        }
        button.image = image
        if button.title != title { button.title = title }
        guard animate, !visibilityChanged, let parent, let current, let previous,
              let curve = MenuSlide.curve(style: style, floating: floating) else {
            parent?.removeAnimation(forKey: kCATransition)
            stop(button)
            return
        }
        guard let direction else {
            if viewport.superlayer != nil, let fresh = snapshot(button) {
                arrange(fresh, parent: parent)
                diagram.refresh(current.id, with: fresh.diagram)
                if let label = fresh.number { number.refresh(current.id, with: label) }
                blank(button)
            } else if viewport.superlayer != nil {
                stop(button)
            } else if layoutChanged {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = Timing(style: style, speed: speed, distance: parent.bounds.width).duration
                fade.timingFunction = style.layerCurve
                parent.add(fade, forKey: kCATransition)
            }
            return
        }
        let landing = motion.unified && motion.landingOnly
        var source: MenuFrame?
        if landing {
            // Keep a single complete Space as the source, even mid-roll.
            button.image = previousImage
            button.title = previousTitle
            source = snapshot(button, splitNumber: true)
            button.image = image
            button.title = title
        }
        guard let fresh = snapshot(button, splitNumber: landing),
              landing ? source != nil : (old != nil || viewport.superlayer != nil) else {
            stop(button)
            return
        }
        parent.removeAnimation(forKey: kCATransition)
        if viewport.superlayer == nil { parent.addSublayer(viewport) }
        arrange(fresh, parent: parent)
        blank(button)
        pendingLanding = nil
        generation += 1
        let token = generation
        let finish: () -> Void = { [weak self, weak button] in
            DispatchQueue.main.async {
                guard let self, let button, self.generation == token else { return }
                self.finishSlide(button, token: token)
            }
        }
        let duration = pace.duration(full: MenuSlide.duration(style: style, speed: speed) * motion.diagramMS / 350)
        if landing, let source {
            incomingFocus.cancel()
            focusDeadline = 0
            diagram.clear()
            button.displayIfNeeded()
            let card = CALayer()
            card.bounds = CGRect(origin: .zero, size: fresh.size)
            card.position = CGPoint(x: viewport.bounds.midX, y: viewport.bounds.midY)
            diagram.layer.addSublayer(card)
            // Keep the left edge fixed against the digit slot. The old and
            // new diagrams can have different widths (floating vs tiled).
            let lane = CALayer()
            lane.masksToBounds = true
            let width = max(source.diagram.bounds.width, fresh.diagram.bounds.width)
            let divider = fresh.number?.bounds.width ?? 0
            lane.frame = CGRect(x: divider, y: 0,
                                width: width, height: fresh.size.height)
            card.addSublayer(lane)
            let distance = pace.interpolate(from: 4, to: width + 2) * (direction == .fromRight ? 1 : -1)
            incomingDiagram = fresh.diagram
            let diagrams = [source.diagram, fresh.diagram]
            for part in diagrams {
                let offset = part === fresh.diagram ? distance : 0
                part.frame.origin = CGPoint(x: offset, y: 0)
                lane.addSublayer(part)
            }
            var digits: [CALayer] = []
            if let outgoing = source.number, let incoming = fresh.number {
                // Preserve the destination icon's alignment even across 9 ↔ 10.
                let clip = CALayer()
                clip.masksToBounds = true
                let height: CGFloat = 16
                let digitWidth = max(outgoing.bounds.width, incoming.bounds.width)
                clip.frame = CGRect(x: divider - digitWidth, y: floor((fresh.size.height - height) / 2),
                                    width: digitWidth, height: height)
                card.addSublayer(clip)
                let delta = pace.weight * (direction == .fromRight ? height : -height)
                outgoing.position = CGPoint(x: digitWidth - outgoing.bounds.midX, y: height / 2)
                incoming.position = CGPoint(x: digitWidth - incoming.bounds.midX, y: height / 2 + delta)
                digits = [outgoing, incoming]
                for digit in digits { clip.addSublayer(digit) }
            }
            let easing = CAMediaTimingFunction(controlPoints: 0.20, 0.34, Float(motion.landingBraking), 1)
            let rollDelay = pace.weight * Double(motion.timing.rollDelayMS) / 1000 / min(1.5, max(0.5, speed))
            let rollDistance = pace.weight * (direction == .fromRight ? -16 : 16)
            let marginSeconds = pace.weight * Double(motion.timing.delayMS) / 1000
            let fullRoll = Double(motion.timing.rollMS) / 1000 / min(1.5, max(0.5, speed))
            let rollDuration = pace.duration(full: fullRoll)
            let start: @MainActor () -> Void = {
                CATransaction.begin()
                CATransaction.setCompletionBlock(finish)
                let earliest = CACurrentMediaTime()
                // Shorter tracks overlap. Fade the two bitmaps in place
                // instead of leaving a second digit or column at the edge.
                func blend(_ layer: CALayer, incoming: Bool, delay: Double, length: Double) {
                    guard pace != .full else { return }
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = incoming ? 0.68 * (1 - pace.weight) : pace.weight
                    fade.toValue = incoming ? 1.0 : 0.0
                    // Only fade during the overlapping portion of the trip.
                    let span = length * (1 - pace.weight)
                    let offset = incoming ? 0 : length - span
                    fade.beginTime = layer.convertTime(earliest + delay + offset, from: nil)
                    fade.duration = span
                    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    fade.fillMode = .both
                    fade.isRemovedOnCompletion = false
                    layer.add(fade, forKey: "opacity")
                }
                for part in diagrams {
                    blend(part, incoming: part === fresh.diagram, delay: 0, length: duration)
                    let glide = CABasicAnimation(keyPath: "position.x")
                    glide.fromValue = part.position.x
                    glide.toValue = part.position.x - distance
                    glide.beginTime = part.convertTime(earliest, from: nil)
                    glide.duration = duration
                    glide.timingFunction = easing
                    glide.isRemovedOnCompletion = false
                    glide.fillMode = .both
                    part.add(glide, forKey: "position.x")
                }
                for digit in digits {
                    blend(digit, incoming: digit === fresh.number, delay: rollDelay, length: rollDuration)
                    let roll = CABasicAnimation(keyPath: "position.y")
                    roll.fromValue = digit.position.y
                    roll.toValue = digit.position.y + rollDistance
                    roll.beginTime = digit.convertTime(earliest + rollDelay, from: nil)
                    roll.duration = rollDuration
                    roll.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.10, 0.30, 1)
                    roll.fillMode = .both
                    roll.isRemovedOnCompletion = false
                    digit.add(roll, forKey: "position.y")
                }
                CATransaction.commit()
            }
            if let arrival {
                pendingLanding = (current.id, { [weak self, weak button] in
                    self?.presentLanding(token, in: button?.window, earliest: arrival + marginSeconds, start: start)
                })
                // Keep the full glide if the Space notification is late or absent.
                let delay = max(0, arrival + 0.32 - CACurrentMediaTime())
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.generation == token else { return }
                    self.confirmLanding(on: current.id)
                }
            } else if pace != .full {
                // The Space is already current. Never enqueue a burst behind
                // visibility retries belonging to a previous shortcut.
                start()
            } else {
                presentLanding(token, in: button.window, earliest: CACurrentMediaTime(), start: start)
            }
            return
        }
        CATransaction.setCompletionBlock(finish)
        if motion.unified {
            let glide = CAMediaTimingFunction(controlPoints: 0.28, 0.26, Float(motion.braking), 1)
            diagram.slide(from: previous.id, to: current.id, old: old?.diagram, fresh: fresh.diagram,
                          direction: direction, duration: duration, curve: glide, depth: 0, unified: true)
            return
        }
        let easing = style == .native && !floating
            ? CAMediaTimingFunction(controlPoints: 0.26, 0.32, Float(motion.braking), 1) : curve
        diagram.slide(from: previous.id, to: current.id, old: old?.diagram, fresh: fresh.diagram,
                      direction: direction, duration: duration, curve: easing, depth: motion.depth)
        if let label = fresh.number {
            number.slide(from: previous.id, to: current.id, old: old?.number, fresh: label,
                         direction: direction, duration: motion.numberMS / 1000 / min(1.5, max(0.5, speed)),
                         curve: CAMediaTimingFunction(controlPoints: 0.32, 0.10, 0.30, 1), depth: 0)
        }
    }
}
