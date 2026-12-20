import Columns
import Testing
@testable import Preview

@Test func twoLeftPressesVisitTheMiddleColumnBeforeTheLast() throws {
    var strip = Strip()
    strip.update(windows: [1, 2, 3], focused: 3)
    let first = strip.navigate(.left, from: 3)
    #expect(first == 2)
    var queue = NavigationSteps()
    queue.append(.left, event: 1.25, space: 6, strip: strip)
    #expect(strip.current == 2)
    let pending = queue.next(space: 6, focus: strip.current)
    let step = try #require(pending)
    #expect(step.from == 2)
    #expect(step.to == 1)
    #expect(step.event == 1.25)
    #expect(step.space == 6)
    #expect(strip.navigate(step.command, from: step.from) == 1)
    #expect(queue.next(space: 6, focus: strip.current) == nil)
}

@Test func queuedArrowsKeepTheirOrderWithoutAccumulatingBeyondAnEdge() {
    var strip = Strip()
    strip.update(windows: [1, 2, 3, 4], focused: 2)
    var queue = NavigationSteps()
    for command in [Command.right, .right, .right, .right, .left, .left, .left, .left, .right] {
        queue.append(command, event: 1, space: 6, strip: strip)
    }
    var destinations = [UInt32]()
    while let step = queue.next(space: 6, focus: strip.current) {
        #expect(step.from == strip.current)
        let to = strip.navigate(step.command, from: step.from)
        #expect(to == step.to)
        destinations.append(step.to)
    }
    #expect(destinations == [3, 4, 3, 2, 1, 2])
}

@Test func queuedArrowsFollowTheSelectedWindowOfEachColumn() {
    var strip = Strip()
    strip.update(windows: [1, 2, 3, 4], focused: 4)
    _ = strip.navigate(.groupLeft, from: 3)
    _ = strip.navigate(.right, from: 3)
    var queue = NavigationSteps()
    queue.append(.swapLeft, event: 0, space: 6, strip: strip)
    queue.append(.left, event: 1, space: 6, strip: strip)
    queue.append(.left, event: 2, space: 6, strip: strip)
    #expect(queue.next(space: 6, focus: 4)?.to == 3)
    #expect(queue.next(space: 6, focus: 3)?.to == 1)
    #expect(queue.next(space: 6, focus: strip.current) == nil)
}

@Test func staleNavigationDiscardsTheEntireSequence() {
    var strip = Strip()
    strip.update(windows: [1, 2, 3], focused: 3)
    for (space, focus) in [(UInt64(7), UInt32(3)), (6, 2)] {
        var queue = NavigationSteps()
        queue.append(.left, event: 1, space: 6, strip: strip)
        queue.append(.left, event: 2, space: 6, strip: strip)
        #expect(queue.next(space: space, focus: focus) == nil)
        #expect(queue.next(space: 6, focus: 3) == nil)
        #expect(queue.next(space: 6, focus: 2) == nil)
    }
}
