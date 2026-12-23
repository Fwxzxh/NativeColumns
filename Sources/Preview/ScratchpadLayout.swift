import AppKit

enum ScratchpadLayout {
    struct Member {
        let id: UInt32
        let size: CGSize
        let flexible: Bool
    }

    // Pack free windows only on explicit arrangement or when adding a member.
    // Never resize a phone, calculator or another fixed-size utility.
    static func frames(_ members: [Member], in area: CGRect) -> [UInt32: CGRect] {
        let gap: CGFloat = 18
        let box = area.insetBy(dx: gap, dy: gap)
        guard !members.isEmpty, !box.isEmpty else { return [:] }
        let sorted = members.sorted { $0.flexible && !$1.flexible }
        let flexible = sorted.filter(\.flexible).count
        let fixed = sorted.filter { !$0.flexible }.reduce(CGFloat.zero) { $0 + $1.size.width }
        let available = (box.width - fixed - gap * CGFloat(sorted.count - 1)) / CGFloat(max(1, flexible))
        var rows: [[(UInt32, CGSize)]] = [[]]
        var width: CGFloat = 0
        for item in sorted {
            var size = item.size
            if item.flexible {
                size.width = min(box.width, size.width, available >= 480 ? floor(available) : box.width)
                size.height = min(box.height, size.height)
            }
            if width > 0 && width + gap + size.width > box.width {
                rows.append([])
                width = 0
            }
            rows[rows.count - 1].append((item.id, size))
            width += (width > 0 ? gap : 0) + size.width
        }
        let heights = rows.map { row in row.map { $0.1.height }.max() ?? 0 }
        let total = heights.reduce(0,+) + gap * CGFloat(rows.count - 1)
        var y = box.midY - total / 2
        var result: [UInt32: CGRect] = [:]
        for (index, row) in rows.enumerated() {
            let length = row.reduce(CGFloat.zero) { $0 + $1.1.width } + gap * CGFloat(row.count - 1)
            var x = box.midX - length / 2
            for (id, size) in row {
                let top = y + (heights[index] - size.height) / 2
                result[id] = CGRect(x: max(area.minX, x.rounded()),
                    y: max(area.minY, min(top.rounded(), area.maxY - size.height)),
                    width: size.width, height: size.height)
                x += size.width + gap
            }
            y += heights[index] + gap
        }
        return result
    }
}

@MainActor
final class ScratchpadShade: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .black
        alphaValue = 0.12
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        hasShadow = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(below id: UInt32) {
        guard let screen = NSScreen.screens.first else { return }
        if frame != screen.visibleFrame { setFrame(screen.visibleFrame, display: false) }
        order(.below, relativeTo: Int(id))
    }
}
