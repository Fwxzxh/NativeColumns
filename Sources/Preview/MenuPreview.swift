import SwiftUI
import Columns

// An isolated status item for design iterations. Never launch the manager,
// register shortcuts, inspect real windows or modify the user's preferences.
@MainActor final class MenuPreview: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let animator = MenuAnimator()
    private var previous: SpaceInfo?
    private var step = 0

    func configure(_ tip: String, fixedWidth: Bool = false) {
        if fixedWidth { item.length = MenuGlyph.itemWidth(compact: false, numbered: true) }
        guard let button = item.button else { return }
        button.wantsLayer = true
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        button.imagePosition = .imageTrailing
        button.toolTip = tip
    }

    static func run() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let preview = MenuPreview()
        guard let button = preview.item.button else { exit(1) }
        preview.configure("NativeColumns · Vista previa 1 ↔ 4 ↔ 5 flotante ↔ 6 vacío · Clic para cerrar")
        button.target = preview
        button.action = #selector(closePreview)
        preview.draw()
        let timer = Timer(timeInterval: 1.8, repeats: true) { [weak preview] _ in
            MainActor.assumeIsolated { preview?.draw() }
        }
        RunLoop.main.add(timer, forMode: .common)
        DispatchQueue.main.asyncAfter(deadline: .now() + 18) { preview.closePreview() }
        withExtendedLifetime(preview) { app.run() }
        exit(0)
    }

    @objc private func closePreview() {
        NSStatusBar.system.removeStatusItem(item)
        NSApp.terminate(nil)
    }

    private func draw() {
        let number = [1, 4, 5, 6, 5, 4][step % 6]
        step += 1
        show(number)
    }

    func show(_ number: Int, motion: MenuMotion = MenuMotion(), hideNumber: Bool = false) {
        guard let button = item.button else { return }
        animator.motion = motion
        let space = SpaceInfo(id: UInt64(number), key: "preview", number: number, current: true)
        var strip = Strip()
        let ids: [UInt32] = number == 1 ? [1,2] : (number == 10 ? [7,8,9] : [3,4,5,6])
        strip.update(windows: ids, focused: ids[1])
        let map = FloatingMap(area: CGRect(x: 0, y: 0, width: 1600, height: 900), windows: [
            .init(id: 1, frame: CGRect(x: 640, y: 300, width: 890, height: 560)),
            .init(id: 2, frame: CGRect(x: 50, y: 40, width: 970, height: 650))
        ], focus: 1)
        // Include off-screen columns so the lower viewport marker is visible.
        let frames = Dictionary(uniqueKeysWithValues: ids.enumerated().map { index, id in
            (id, CGRect(x: (index - 1) * 800, y: 0, width: 800, height: 900))
        })
        let diagram = number == 4 ? strip.diagram(frames: frames, viewport: map.area) : strip.diagram()
        let floating = number == 5 || number == 6
        let glyph = MenuGlyph(diagram: floating ? nil : diagram,
                              focus: floating ? nil : ids[1], trusted: true, available: true,
                              floatingMap: number == 5 ? map : nil)
        animator.update(button, image: glyph.image(previousWidth: animator.image?.size.width), title: hideNumber ? "" : MenuGlyph.spaceTitle(number),
                        previous: previous, current: space, layoutChanged: false, style: .native, speed: 1,
                        reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, floating: glyph.floating)
        previous = space
    }
}
