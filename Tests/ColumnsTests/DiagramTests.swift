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
