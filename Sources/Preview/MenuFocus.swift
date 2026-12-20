import AppKit
import Columns

// All coordinates are in the menu icon's flipped drawing space.
struct MenuPose: Equatable, Sendable {
    var focus: CGRect?
    var thumbs: [UInt32: CGRect]
    var marker: CGRect?

    init(cells: [DiagramCell], focus: UInt32?, compact: Bool, viewport: Range<CGFloat>?) {
        marker = viewport.map { CGRect(x: $0.lowerBound, y: 16.5, width: $0.upperBound - $0.lowerBound, height: 1.5) }
        thumbs = [:]
        for cell in cells {
            let box = Self.box(cell, compact: compact, marker: marker != nil)
            if let index = cell.tabs.firstIndex(of: cell.id), let first = cell.tabs.first {
                thumbs[first] = Self.thumb(box, index, cell.tabs.count)
            }
            if cell.id == focus { self.focus = Self.body(cell, box) }
        }
    }

    static func box(_ cell: DiagramCell, compact: Bool, marker: Bool) -> CGRect {
        cell.rect.insetBy(dx: compact ? 0.85 : 1.1, dy: 0.85)
            .offsetBy(dx: 0, dy: !compact && !marker ? 1 : 0)
    }

    static func body(_ cell: DiagramCell, _ box: CGRect) -> CGRect {
        cell.tabs.isEmpty ? box : box.divided(atDistance: 4.5, from: .minYEdge).remainder
    }

    static func thumb(_ box: CGRect, _ index: Int, _ count: Int) -> CGRect {
        let width = min(box.width / 2, max(1.6, box.width / CGFloat(count) - 0.7))
        let x = (box.width - width) * CGFloat(index) / CGFloat(max(1, count - 1))
        return CGRect(x: box.minX + x, y: box.minY, width: width, height: 2.5)
    }
}
