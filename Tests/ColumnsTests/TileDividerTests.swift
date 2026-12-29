import AppKit
@testable import Preview
import Foundation
import Testing
@testable import Columns

private let bounds = CGRect(x: 12, y: 34, width: 2536, height: 1394)
private let area = bounds.insetBy(dx: -16, dy: -16)
private let minimums: [UInt32: CGSize] = [
    1: AppSizeConstraints.minimum("com.tinyspeck.slackmacgap"),
    2: AppSizeConstraints.minimum("com.spotify.client"),
    3: AppSizeConstraints.minimum("com.apple.Music"),
    4: CGSize(width: 350, height: 180)
]

private func layout(tabs: Bool = false) throws -> Strip {
    var strip = Strip()
    strip.update(windows: [1,2,3], focused: 3)
    return try #require(strip.arranging(.group(3,2,tabs: tabs), box: bounds, gap: 16, minimums: minimums))
}

private func frames(_ strip: Strip) -> [UInt32: CGRect] {
    strip.constrained(in: area, minimums: minimums, focus: 3, gap: 16)
}

@Test func spotifyAndMusicShareOneBoundaryFromEitherEdge() throws {
    var strip = try layout()
    let start = frames(strip)
    let row = try #require(strip.dividers(in: bounds, frames: start, minimums: minimums).first { !$0.vertical })
    #expect(row.rect == CGRect(x: 1288, y: 723, width: 1260, height: 16))
    let targets = row.targets(100)
    #expect(targets[2] == CGRect(x: 1288, y: 34, width: 1260, height: 789))
    #expect(targets[3] == CGRect(x: 1288, y: 839, width: 1260, height: 589))
    for (id, frame) in targets { #expect(row.displacement(of: id, to: frame) == 100) }
    #expect(row.displacement(of: 3, to: try #require(start[3]).offsetBy(dx: 0, dy: 20)) == nil)
    strip.resize(row, by: 100, box: bounds, gap: 16)
    let restored = try JSONDecoder().decode(Strip.self, from: JSONEncoder().encode(strip))
    #expect(frames(restored) == start.merging(targets) { _, new in new })
    #expect(restored.current == 3)
}

@Test func rowDragClampsBothWaysAndReversesWithoutDrift() throws {
    let strip = try layout()
    let row = try #require(strip.dividers(in: bounds, frames: frames(strip), minimums: minimums).first { !$0.vertical })
    #expect(row.targets(-900)[2]?.height == 600)
    #expect(row.targets(900)[3]?.height == 250)
    #expect(row.targets(0)[2]?.height == 689)
    #expect(row.targets(-1.7)[3]?.height == 691)
}

@Test(arguments: [true, false])
func columnDragResizesEveryMemberAndUsesLargestMinimum(tabs: Bool) throws {
    var strip = try layout(tabs: tabs)
    let start = frames(strip)
    let dividers = strip.dividers(in: bounds, frames: start, minimums: minimums)
    #expect(dividers.count == (tabs ? 1 : 2))
    let column = try #require(dividers.first { $0.vertical })
    let targets = column.targets(600)
    #expect(targets[1]?.width == 1720)
    #expect(targets[2]?.width == 800)
    #expect(targets[3]?.minX == 1748)
    for (id, frame) in targets { #expect(column.displacement(of: id, to: frame) == 460) }
    strip.resize(column, by: 600, box: bounds, gap: 16)
    #expect(frames(strip) == targets)
    #expect(strip.columnInfo.last?.tabbed == tabs)
}

@Test func thirdRowKeepsItsMeasuredShare() throws {
    var strip = try layout()
    strip.update(windows: [1,2,3,4], focused: 3)
    strip = try #require(strip.arranging(.group(4,2,tabs: false), box: bounds, gap: 16, minimums: minimums))
    let start = frames(strip)
    let divider = try #require(strip.dividers(in: bounds, frames: start, minimums: minimums).first { $0.before == [3] })
    strip.resize(divider, by: -60, box: bounds, gap: 16)
    #expect(frames(strip) == start.merging(divider.targets(-60)) { _, new in new })
}

@Test func noDividersForMissingOrOffscreenParticipants() throws {
    let strip = try layout()
    var partial = frames(strip)
    partial[2] = nil
    #expect(strip.dividers(in: bounds, frames: partial, minimums: minimums).isEmpty)
    #expect(strip.dividers(in: bounds, frames: frames(strip).mapValues { $0.offsetBy(dx: 3000, dy: 0) },
                           minimums: minimums).isEmpty)
}

@MainActor @Test func focusRingTracksBothSidesInsideOneCanvas() throws {
    let strip = try layout()
    let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let dividers = strip.dividers(in: bounds, frames: frames(strip), minimums: minimums)
    for divider in dividers {
        #expect(divider.maximumFrame(for: 99) == nil)
        for id in divider.before + divider.after {
            let maximum = try #require(divider.maximumFrame(for: id))
            let canvas = try #require(OutlineGeometry.bounds(maximum, screen: screen, width: 2, gap: 3))
            let base = CGRect(origin: .zero, size: canvas.size)
            let view = OutlineView(frame: base)
            let root = try #require(view.layer)
            let artwork = try #require(root.sublayers?.first)
            for delta: CGFloat in [0, 90, -1000, 1000, -12, 0] {
                let target = try #require(divider.targets(delta)[id])
                let local = MissionPath.localBounds(frame: target, destination: maximum, base: base)
                #expect(base.contains(local))
                let actual = local.offsetBy(dx: canvas.minX, dy: canvas.minY)
                #expect(actual == OutlineGeometry.bounds(target, screen: screen, width: 2, gap: 3))
                view.render(size: local.size, scale: 2, radii: [6, 9, 6, 9], thickness: 2,
                            continuous: true, color: NSColor.blue.cgColor, origin: local.origin,
                            canvasHeight: canvas.height)
                let y = root.isGeometryFlipped ? canvas.height - local.maxY : local.minY
                #expect(artwork.frame == CGRect(x: local.minX, y: y, width: local.width, height: local.height))
                #expect(artwork.animationKeys()?.isEmpty != false)
            }
        }
    }
}

@Test func dividerOutlineWaitsForActualWindowAndCatchesUpWhilePointerIsStill() throws {
    let strip = try layout()
    let row = try #require(strip.dividers(in: bounds, frames: frames(strip), minimums: minimums).first { !$0.vertical })
    let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let maximum = try #require(row.maximumFrame(for: 3))
    let canvasBounds = try #require(OutlineGeometry.bounds(maximum, screen: screen, width: 2))
    var canvas = DividerCanvas(maximum: maximum, bounds: canvasBounds)
    let initial = try #require(row.targets(0)[3])
    let requested = try #require(row.targets(100)[3])
    #expect(canvas.sample(initial) != nil)
    // The app is still processing the resize while the pointer is at +100.
    #expect(canvas.sample(initial) == nil)
    #expect(canvas.sample(.zero) == nil)
    #expect(canvas.latest == OutlineGeometry.bounds(initial, screen: screen, width: 2))
    var intermediate = initial
    intermediate.size = requested.size
    #expect(canvas.sample(intermediate) != nil)
    #expect(canvas.latest == OutlineGeometry.bounds(intermediate, screen: screen, width: 2))
    #expect(canvas.sample(requested) != nil)
    #expect(canvas.latest == OutlineGeometry.bounds(requested, screen: screen, width: 2))
    #expect(canvas.sample(requested) == nil)
}

@Test func dividerHandleOnlyCapturesTheMiddleOfTheGap() throws {
    let strip = try layout()
    let dividers = strip.dividers(in: bounds, frames: frames(strip), minimums: minimums)
    let row = try #require(dividers.first { !$0.vertical })
    let column = try #require(dividers.first { $0.vertical })
    #expect(row.handleRect == CGRect(x: 1892, y: 727, width: 52, height: 8))
    #expect(column.handleRect == CGRect(x: 1276, y: 705, width: 8, height: 52))
    for divider in dividers {
        let gap = divider.rect
        let handle = divider.handleRect
        #expect(gap.contains(handle))
        #expect(handle.contains(CGPoint(x: gap.midX, y: gap.midY)))
        #expect(!handle.contains(CGPoint(x: gap.minX + 1, y: gap.midY)))
        #expect(!handle.contains(CGPoint(x: gap.midX, y: gap.minY + 1)))
    }
}
