import AppKit
import Columns

enum MenuSlide: Equatable {
    case fromRight, fromLeft

    init?(previous: SpaceInfo?, current: SpaceInfo?) {
        guard let previous, let current, previous.id != current.id,
              previous.number != current.number else { return nil }
        self = current.number > previous.number ? .fromRight : .fromLeft
    }

    // Align the outgoing edge with the incoming diagram. The viewport
    // already has its destination width, even for a narrow-to-wide jump.
    func offsets(old: CGFloat, new: CGFloat, progress: CGFloat) -> (outgoing: CGFloat, incoming: CGFloat) {
        let p = min(1, max(0, progress))
        let travel = new + 3
        switch self {
        case .fromRight: return (new - old - travel * p, travel * (1 - p))
        case .fromLeft: return (travel * p, -travel * (1 - p))
        }
    }

    @MainActor func frame(from old: NSImage, to new: NSImage, progress: CGFloat) -> NSImage {
        let x = offsets(old: old.size.width, new: new.size.width, progress: progress)
        let size = new.size
        let image = NSImage(size: size, flipped: false) { _ in
            for (icon, offset) in [(old, x.outgoing), (new, x.incoming)] {
                let y = (size.height - icon.size.height) / 2
                icon.draw(at: NSPoint(x: offset, y: y), from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

@MainActor final class MenuAnimator {
    private var timer: Timer?
    private var destination: NSImage?

    func stop() {
        timer?.invalidate()
        timer = nil
        destination = nil
    }

    func updateDestination(_ image: NSImage) -> Bool {
        guard timer != nil else { return false }
        destination = image
        return true
    }

    func start(_ direction: MenuSlide, button: NSStatusBarButton, from old: NSImage,
               to new: NSImage, timing: Timing) {
        stop()
        destination = new
        let start = CACurrentMediaTime()
        button.image = direction.frame(from: old, to: new, progress: 0)
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self, weak button] timer in
            guard let self, let button else { timer.invalidate(); return }
            MainActor.assumeIsolated {
                guard let target = self.destination else { self.stop(); return }
                let elapsed = CACurrentMediaTime() - start
                if elapsed >= timing.duration || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    self.stop()
                    button.image = target
                } else {
                    button.image = direction.frame(from: old, to: target, progress: timing.sample(at: elapsed).progress)
                }
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}
