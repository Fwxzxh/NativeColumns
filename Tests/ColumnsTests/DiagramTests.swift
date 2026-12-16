import Columns
import Foundation
import Testing

@Test func statusMapIncludesFocusInLongStrip() {
    var strip = Strip()
    strip.update(windows: [1, 2, 3, 4, 5, 6], focused: 5)
    let map = strip.diagram()
    let icon = map.cells(size: CGSize(width: 22, height: 16), compact: true, focus: 6)
    #expect(icon.map(\.id) == [4, 5, 6])
    let all = map.cells(size: map.previewSize, compact: false, focus: 6)
    #expect(all.map(\.id) == strip.order)
    #expect(all.last?.rect.maxX == map.previewSize.width)
    #expect(all.allSatisfy { $0.rect.width >= 38 })
}

@Test func diagramReflectsMeasuredWidthsAndStacks() {
    var s = Strip()
    s.update(windows: [1, 2, 3], focused: 2)
    _ = s.navigate(.moveLeft, from: 2)
    _ = s.navigate(.taller, from: 2)
    _ = s.navigate(.fullWidth, from: 3)
    let frames = s.allFrames(
        in: CGRect(x: 0, y: 0, width: 1800, height: 900), minimums: [1: .zero, 2: .zero, 3: .zero], focus: 3)
    let diagram = s.diagram(frames: frames)
    let cells = diagram.cells(size: diagram.previewSize, compact: false, focus: 3)
    #expect(diagram.count == 2)
    #expect(cells[0].rect.maxY == cells[1].rect.minY)
    #expect(cells[1].rect.height > cells[0].rect.height)
    #expect(cells[2].rect.width > cells[0].rect.width)
    #expect(cells[0].rect.maxX == cells[2].rect.minX)
}

@Test func diagramHandlesEmptyAndTallStacks() {
    var s = Strip()
    #expect(s.diagram().cells(size: CGSize(width: 22, height: 16), compact: true, focus: nil).isEmpty)
    s.update(windows: [1, 2, 3, 4, 5], focused: 1)
    for id: UInt32 in [2, 3, 4, 5] { _ = s.navigate(.moveLeft, from: id) }
    let map = s.diagram()
    #expect(map.count == 1)
    #expect(map.cells(size: CGSize(width: 22, height: 16), compact: true, focus: 5).map(\.id) == [3, 4, 5])
    #expect(map.cells(size: map.previewSize, compact: false, focus: 1).count == 5)
}

@Test func expandedIndicatorReflectsExactRatiosAndViewport() {
    var strip = Strip()
    strip.update(windows: [1, 2, 3], focused: 2)
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 700)
    let frames = [
        UInt32(1): CGRect(x: -500, y: 0, width: 1000, height: 700),
        2: CGRect(x: 500, y: 0, width: 500, height: 700),
        3: CGRect(x: 1000, y: 0, width: 500, height: 700),
    ]
    let diagram = strip.diagram(frames: frames, viewport: screen)
    #expect(diagram.barWidth == 46)
    let cells = diagram.cells(size: CGSize(width: diagram.barWidth, height: 16), compact: true, focus: 2)
    #expect(cells.map(\.rect.width) == [23, 11.5, 11.5])
    #expect(diagram.viewport(in: cells) == 11.5..<34.5)
    let preview = diagram.cells(size: diagram.previewSize, compact: false, focus: 2)
    #expect(diagram.viewport(in: preview) == 92..<276)
    #expect(preview[0].rect.width == 2 * preview[1].rect.width)
}

@Test func adaptiveBarStaysBoundedAndIncludesFocusedColumn() {
    var strip = Strip()
    strip.update(windows: Array(1...12), focused: 11)
    let map = strip.diagram()
    #expect(map.barWidth == 64)
    let cells = map.cells(size: CGSize(width: map.barWidth, height: 16), compact: true, focus: 11)
    #expect(cells.count == 8)
    #expect(cells.contains { $0.id == 11 })
    #expect(map.viewport(in: cells) == nil)
    #expect(map.cells(size: CGSize(width: 22, height: 16), compact: true, focus: 11).count == 3)
}

@Test func menuScalesWithScreenAndIgnoresScrollForLayoutChanges() {
    var strip = Strip()
    strip.update(windows: [1, 2], focused: 1)
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 900)
    let frames: [UInt32: CGRect] = [1: screen, 2: screen.offsetBy(dx: 1800, dy: 0)]
    let map = strip.diagram(frames: frames, viewport: screen)
    let shifted = strip.diagram(frames: frames, viewport: screen.offsetBy(dx: 1800, dy: 0))
    #expect(map != shifted)
    #expect(map.sameLayout(as: shifted))
    #expect(shifted.barWidth == map.barWidth)
    #expect(map.barWidth == 64)
    let half = strip.diagram(frames: frames.mapValues { $0.insetBy(dx: 450, dy: 0) }, viewport: screen)
    #expect(!map.sameLayout(as: half))
    #expect(half.barWidth == 32)
    #expect(half.previewSize == CGSize(width: 320, height: 160))
}
