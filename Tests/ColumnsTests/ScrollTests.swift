import Columns
import Foundation
import Testing

private let area = CGRect(x: 0, y: 30, width: 2560, height: 1410)
private let minimums: [UInt32: CGSize] = [
    1: AppSizeConstraints.minimum("com.mitchellh.ghostty"),
    2: AppSizeConstraints.minimum("com.ardia.browser"),
    3: AppSizeConstraints.minimum("dev.zed.Zed")
]

@Test func fullArdiaKeepsItsWidthWhenGhosttyGetsFocus() throws {
    var s = Strip()
    s.update(windows: [1,2], focused: 2)
    #expect(s.navigate(.fullWidth, from: 2) == 2)
    let full = try #require(s.scroll(in: area, minimums: minimums, focus: 2)[2])
    #expect(full == CGRect(x: 12, y: 42, width: 2536, height: 1386))
    for _ in 0..<5 {
        s.update(windows: [2,1], focused: 2)
        #expect(s.navigate(.left, from: 2) == 1)
        let pair = s.scroll(in: area, minimums: minimums, focus: 1)
        #expect(pair[1] == CGRect(x: 12,y: 42,width: 1262,height: 1386))
        let partial = try #require(pair[2])
        #expect(partial.minX == 1286)
        #expect(partial.intersection(area).width == 1274)
        #expect(FrameChange.steps(from: full, to: partial) == [.move(partial.origin)])
        s.update(windows: [1,2], focused: 1)
        #expect(s.navigate(.right, from: 1) == 2)
        let focused = s.scroll(in: area, minimums: minimums, focus: 2)
        #expect(focused[2] == full)
        #expect(focused[1] == nil)
        #expect(FrameChange.steps(from: partial, to: full) == [.move(full.origin)])
    }
}

@Test func independentSpacesAndPartialLeftEdge() throws {
    var a = Strip()
    a.update(windows: [2,1], focused: 2)
    var b = a
    _ = a.navigate(.fullWidth, from: 2)
    let visible = a.scroll(in: area, minimums: minimums, focus: 1)
    let left = try #require(visible[2])
    #expect(left.minX == -1262)
    #expect(left.width == 2536)
    #expect(visible[1]?.maxX == 2548)
    #expect(a.offset == 1274)
    #expect(b.scroll(in: area, minimums: minimums, focus: 1)[2]?.width == 1262)
    #expect(b.offset == 0)
    a.update(windows: [1], focused: 1)
    #expect(a.scroll(in: area, minimums: minimums, focus: 1)[1]?.minX == 12)
    #expect(a.offset == 0)
}

@Test func verticalStackMovesAsOneColumn() {
    var s = Strip()
    s.update(windows: [1,2,3], focused: 3)
    _ = s.navigate(.groupLeft, from: 3)
    _ = s.navigate(.fullWidth, from: 3)
    let before = s.scroll(in: area, minimums: minimums, focus: 3)
    let after = s.scroll(in: area, minimums: minimums, focus: 1)
    for id: UInt32 in [2,3] {
        #expect(before[id]?.offsetBy(dx: 1274, dy: 0) == after[id])
    }
}

@Test func continuousArdiaAndTwoTerminals() throws {
    var strip = Strip()
    strip.update(windows: [2,1,3], focused: 2)
    _ = strip.navigate(.fullWidth, from: 2)
    var previous = strip.allFrames(in: area, minimums: minimums, focus: 2)
    #expect(previous.count == 3)
    for focus: UInt32 in [1,3,1,2,3,2] {
        let old = strip.offset
        let result = strip.allFrames(in: area, minimums: minimums, focus: focus)
        let paths = try [2,1,3].map { raw in
            let id = UInt32(raw)
            let current = try #require(previous[id])
            let target = try #require(result[id])
            let physical = ColumnPath(current: current, target: current, area: area, travel: 0, interruptedX: nil).frame(1)
            return ColumnPath(current: physical, target: target, area: area, travel: old - strip.offset, interruptedX: nil)
        }
        for sample in 0...100 {
            let t = Double(sample) / 100
            let frames = paths.map { $0.frame(t) }
            #expect(frames.allSatisfy { $0.intersects(area) })
            #expect(frames.map(\.width) == [2536,1262,1262])
            let content = area.insetBy(dx: 12, dy: 12)
            let shown = frames.filter { $0.intersects(content) }
            for (left, right) in zip(shown, shown.dropFirst()) {
                #expect(right.minX - left.maxX == 12)
            }
        }
        let selected = try #require(result[focus])
        #expect(area.contains(selected))
        previous = result
    }
}

@Test func reverseMidFlightWithoutJump() {
    let left = CGRect(x: 12, y: 42, width: 1262, height: 1386)
    let far = left.offsetBy(dx: 2548, dy: 0)
    let outgoing = ColumnPath(current: left, target: far, area: area, travel: 2548, interruptedX: nil)
    for t in [0.1, 0.5, 0.9, 1.0] {
        let rect = outgoing.frame(t)
        let reversed = ColumnPath(current: rect, target: left, area: area, travel: -2548,
                                  interruptedX: outgoing.logicalX(t))
        #expect(reversed.frame(0) == rect)
        #expect(reversed.frame(1) == left)
        #expect(reversed.frame(0.5).minX <= rect.minX)
    }
}

@Test func resizeBeforeSlidingToEdge() {
    let small = CGRect(x: 1286,y: 42,width: 1262,height: 1386)
    let edge = CGRect(x: 2555,y: 42,width: 2536,height: 1386)
    let steps = FrameChange.steps(from: small, to: edge, within: area)
    #expect(steps == [.move(CGPoint(x: 24,y: 42)), .resize(edge.size), .move(edge.origin)])
}

@Test func migrateOverlappingTerminalsWithoutLosingBrowserWidth() throws {
    let launch = Date()
    func window(_ id: UInt32, x: CGFloat, width: CGFloat) -> SavedWindow {
        SavedWindow(space: 4, id: id, pid: id == 2 ? 12 : 13, launch: launch,
                    frame: CGRect(x: x, y: 42, width: width, height: 1386))
    }
    let a = window(2,x: -1262,width: 2536)
    let first = window(1,x: 1286,width: 1262)
    let second = window(3,x: 1286,width: 1262)
    let windows = [first,a,second]
    var journal = Journal()
    for w in windows { journal.remember(w) }
    var strip = try #require(journal.resume(windows,in: area,minimums: minimums))
    let targets = strip.allFrames(in: area, minimums: minimums, focus: first.id)
    #expect(targets[2] == a.frame)
    #expect(targets[1] == first.frame)
    #expect(targets[3]?.minX == 2560)
    #expect(strip.navigate(.right, from: first.id) == second.id)
    #expect(strip.allFrames(in: area, minimums: minimums, focus: second.id)[1]?.minX == 12)
}

@Test func recoverFullBrowserAndEdgeTerminals() throws {
    let launch = Date()
    func record(_ id: UInt32, x: CGFloat, width: CGFloat) -> SavedWindow {
        SavedWindow(space: 4, id: id, pid: id == 2 ? 42 : 43, launch: launch,
                    frame: CGRect(x: x, y: 42, width: width, height: 1386))
    }
    let browser = record(2,x: 12,width: 2536)
    let first = record(1,x: 2555,width: 1262)
    let second = record(3,x: 2556,width: 1262)
    let windows = [browser,second,first]
    var journal = Journal()
    for w in windows { journal.remember(w) }
    var s = try #require(journal.resume(windows,in: area,minimums: minimums))
    #expect(s.order == [2,1,3])
    #expect(s.navigate(.right,from: 2) == 1)
    #expect(s.allFrames(in: area,minimums: minimums,focus: 1)[2]?.width == 2536)
    #expect(journal.resume([browser,second,record(1,x: 100,width: 1262)],in: area,minimums: minimums) == nil)
}

@Test func openingTracksScrollingAndResizingNeighbors() throws {
    let right = CGRect(x: 1286, y: 42, width: 1262, height: 1386)
    let left = right.offsetBy(dx: -1274, dy: 0)
    let full = CGRect(x: 12, y: 42, width: 2536, height: 1386)
    for neighbor in [right, full] {
        let entry = try #require(ColumnPath.opening(target: right, area: area, neighbor: neighbor, destination: left))
        let resize = try #require(ReflowPath(from: neighbor, to: left, in: area))
        #expect(entry.frame(0).intersects(area))
        for step in 0...100 {
            let t = Double(step) / 100
            let incoming = entry.frame(t)
            #expect(incoming.size == right.size)
            #expect(abs(incoming.minX - min(area.maxX - 5, resize.frame(t).maxX + 12)) <= 1)
        }
        #expect(entry.frame(1) == right)
        let back = ColumnPath(current: entry.frame(0.35), target: right.offsetBy(dx: 1274, dy: 0),
                              area: area, travel: 1274, interruptedX: entry.logicalX(0.35))
        #expect(back.frame(0) == entry.frame(0.35))
    }
    #expect(ColumnPath.opening(target: right, area: area, neighbor: left, destination: left) == nil)
    #expect(ColumnPath.opening(target: right, area: area, neighbor: right, destination: right) == nil)
}

@Test func parkedColumnsKeepLogicalDepthOnEitherEdge() {
    let screen = CGRect(x: 0, y: 32, width: 1920, height: 1211)
    let center = CGRect(x: 12, y: 44, width: 1896, height: 1187)
    for sign: CGFloat in [-1, 1] {
        let expected = center.minX + sign * 3816
        for lip in 1...5 {
            var parked = center
            parked.origin.x = sign < 0 ? CGFloat(lip) - center.width : screen.maxX - CGFloat(lip)
            for interrupted: CGFloat? in [nil, expected] {
                let path = ColumnPath(current: parked, target: center, area: screen,
                                      travel: -sign * 3816, interruptedX: interrupted)
                #expect(path.startX == expected)
                #expect(!path.frame(0.45).intersects(screen.insetBy(dx: 12, dy: 12)))
                #expect(path.frame(1) == center)
            }
        }
        let partial = center.offsetBy(dx: sign * 1700, dy: 0)
        let path = ColumnPath(current: partial, target: center, area: screen,
                              travel: -sign * 3816, interruptedX: nil)
        #expect(path.frame(0) == partial)
    }
}

@Test func keyboardRedirectKeepsAdjacentColumnsOnOnePlayhead() throws {
    let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1200)
    let tile = CGRect(x: 12, y: 12, width: 1896, height: 1176)
    let left = ColumnPath(current: tile.offsetBy(dx: -1903, dy: 0), target: tile,
                          area: bounds, travel: 1908, interruptedX: nil)
    let right = ColumnPath(current: tile, target: tile.offsetBy(dx: 1908, dy: 0),
                           area: bounds, travel: 1908, interruptedX: nil)
    let a = try #require(left.redirected(at: 0.65, to: tile.offsetBy(dx: -1908, dy: 0),
                                         in: bounds, travel: -1908))
    let b = try #require(right.redirected(at: 0.65, to: tile, in: bounds, travel: -1908))
    for step in -2...100 {
        let t = Double(step) / 100
        #expect(b.logicalX(t) - a.logicalX(t) == 1908)
    }
    #expect(right.redirected(at: 0.65, to: tile, in: bounds, travel: -900) == nil)
}
