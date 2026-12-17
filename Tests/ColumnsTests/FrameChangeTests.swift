import Columns
import Foundation
import Testing

// Simulate an app that clamps every resize at the display's right and bottom edges.
private func apply(_ steps: [FrameChange], to start: CGRect) -> CGRect {
    var rect = start
    for step in steps {
        switch step {
        case .move(let point):
            rect.origin = CGPoint(x: min(point.x, 2560 - rect.width), y: min(point.y, 1440 - rect.height))
        case .resize(let size):
            rect.size = CGSize(width: min(size.width, 2560 - rect.minX), height: min(size.height, 1440 - rect.minY))
        }
    }
    return rect
}

@Test func ardiaFromRightColumnAndBack() {
    let right = CGRect(x: 1286, y: 42, width: 1262, height: 1386)
    var strip = Strip()
    strip.update(windows: [10010,21287], focused: 21287)
    #expect(strip.navigate(.fullWidth, from: 21287) == 21287)
    let frames = strip.constrained(in: CGRect(x: 0,y: 30,width: 2560,height: 1410),
        minimums: [10010: AppSizeConstraints.minimum("com.mitchellh.ghostty"),
                   21287: AppSizeConstraints.minimum("com.ardia.browser")], focus: 21287)
    let full = CGRect(x: 12, y: 42, width: 2536, height: 1386)
    #expect(frames[21287] == full)
    #expect(apply([.resize(full.size), .move(full.origin)], to: right).width == 1274)
    #expect(apply(FrameChange.steps(from: right, to: full), to: right) == full)
    #expect(apply(FrameChange.steps(from: full, to: right), to: full) == right)
}

@Test func resizeAcrossAxesAndUnchangedFrames() {
    let lower = CGRect(x: 12, y: 742, width: 2536, height: 686)
    let right = CGRect(x: 1286, y: 42, width: 1262, height: 1386)
    #expect(apply(FrameChange.steps(from: lower, to: right), to: lower) == right)
    #expect(apply(FrameChange.steps(from: right, to: lower), to: right) == lower)
    #expect(FrameChange.steps(from: right, to: right).isEmpty)
    #expect(FrameChange.steps(from: right, to: right.offsetBy(dx: -1274, dy: 0)).count == 1)
}

@Test func openingAndClosingAnchorTheOuterEdge() throws {
    let screen = CGRect(x: 0, y: 30, width: 2560, height: 1410)
    let right = CGRect(x: 1286, y: 42, width: 1262, height: 1386)
    let full = CGRect(x: 12, y: 42, width: 2536, height: 1386)
    for (start, end) in [(right, full), (full, right)] {
        let path = try #require(ReflowPath(from: start, to: end, in: screen))
        var current = start
        for tick in 0...24 {
            let frame = path.frame(Double(tick) / 24)
            #expect(frame.maxX == full.maxX)
            #expect(screen.contains(frame))
            current = apply(FrameChange.steps(from: current, to: frame, within: screen), to: current)
            #expect(current == frame)
        }
        #expect(current == end)
    }
}

@Test func reflowKeepsVerticalGapAndRetargetsFromCurrentFrame() throws {
    let screen = CGRect(x: 0, y: 30, width: 2560, height: 1410)
    let top = CGRect(x: 12, y: 42, width: 1262, height: 454)
    let bottom = top.offsetBy(dx: 0, dy: 466)
    let larger = CGRect(x: 12, y: 42, width: 1262, height: 687)
    let a = try #require(ReflowPath(from: top, to: larger, in: screen))
    let b = try #require(ReflowPath(from: bottom, to: larger.offsetBy(dx: 0, dy: 699), in: screen))
    for i in 0...60 {
        let p = Double(i) / 60
        #expect(b.frame(p).minY - a.frame(p).maxY == 12)
    }
    let reverse = try #require(ReflowPath(from: a.frame(0.4), to: top, in: screen))
    #expect(reverse.frame(0) == a.frame(0.4))
    #expect(reverse.frame(1) == top)
    #expect(ReflowPath(from: top, to: top, in: screen) == nil)
    #expect(ReflowPath(from: top, to: top.offsetBy(dx: -500, dy: 0), in: screen) == nil)
}
