import AppKit
import Testing
@testable import Preview

@Test func statusDiagramFollowsMissionControlOrder() {
    func space(_ id: UInt64, _ number: Int) -> SpaceInfo {
        SpaceInfo(id: id, key: String(id), number: number, current: true)
    }
    let one = space(82, 1), four = space(7, 4)
    #expect(MenuSlide(previous: one, current: four) == .fromRight)
    #expect(MenuSlide(previous: four, current: one) == .fromLeft)
    #expect(MenuSlide(previous: nil, current: four) == nil)
    #expect(MenuSlide(previous: one, current: space(82, 2)) == nil)
    #expect(MenuSlide(previous: four, current: four) == nil)
}

@Test func statusDiagramsTravelTogetherAtDifferentWidths() {
    for direction in [MenuSlide.fromLeft, .fromRight] {
        for (old, new) in [(22.0, 22.0), (24, 64), (64, 24)] {
            let start = direction.offsets(old: old, new: new, progress: 0)
            let mid = direction.offsets(old: old, new: new, progress: 0.5)
            let end = direction.offsets(old: old, new: new, progress: 1)
            #expect(end.incoming == 0)
            if direction == .fromRight {
                #expect(start.outgoing + old == new)
                #expect(start.incoming >= new && end.outgoing + old <= 0)
                #expect(mid.outgoing + old < mid.incoming)
            } else {
                #expect(start.outgoing == 0)
                #expect(start.incoming + new <= 0 && end.outgoing >= new)
                #expect(mid.incoming + new < mid.outgoing)
            }
        }
    }
}

@MainActor @Test func incomingMenuPixelsEnterFromTheExpectedSide() throws {
    let size = NSSize(width: 24, height: 16)
    let empty = NSImage(size: size, flipped: false) { _ in true }
    let filled = NSImage(size: size, flipped: false) { rect in
        NSColor.black.setFill()
        rect.fill()
        return true
    }
    for direction in [MenuSlide.fromRight, .fromLeft] {
        let frame = direction.frame(from: empty, to: filled, progress: 0.5)
        let data = try #require(frame.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: data))
        let left = try #require(bitmap.colorAt(x: 2, y: 4))
        let right = try #require(bitmap.colorAt(x: bitmap.pixelsWide - 3, y: 4))
        #expect((left.alphaComponent > 0.9) == (direction == .fromLeft))
        #expect((right.alphaComponent > 0.9) == (direction == .fromRight))
    }
}
