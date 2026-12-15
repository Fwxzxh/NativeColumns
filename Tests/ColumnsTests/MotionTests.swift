import Testing
import Columns

@Test func smoothMotionIsMonotoneAndRefreshIndependent() {
    for rate in [60, 120, 144] {
        let frames = (0...rate).map { ScrollMotion.progress(elapsed: Double($0) / Double(rate)) }
        #expect(frames.first == 0)
        #expect(frames.last == 1)
        #expect(frames.sorted() == frames)
        #expect(frames[1] < 0.01)
        #expect(frames.allSatisfy { (0...1).contains($0) })
    }
    #expect(ScrollMotion.progress(elapsed: ScrollMotion.duration / 2) == 0.5)
    #expect(ScrollMotion.progress(elapsed: -1) == 0)
}

@Test func borderRequiresTwoManagedWindowsAndTiledFocus() {
    var s = Strip()
    s.update(windows: [1], focused: 1)
    #expect(!s.showsFocusBorder(for: 1, mode: .tiled, onScreen: [1,9]))
    s.update(windows: [1,2], focused: 1)
    #expect(s.showsFocusBorder(for: 1, mode: .tiled, onScreen: [1,2]))
    #expect(!s.showsFocusBorder(for: 1, mode: .tiled, onScreen: [1,9]))
    #expect(!s.showsFocusBorder(for: 9, mode: .tiled, onScreen: [1,2,9]))
    for mode in [WindowMode.floating, .ignored, .deferred] {
        #expect(!s.showsFocusBorder(for: 1, mode: mode, onScreen: [1,2]))
    }
    _ = s.navigate(.groupRight, from: 1)
    #expect(s.showsFocusBorder(for: 1, mode: .tiled, onScreen: [1,2]))
}

@Test func systemTimingMatchesCoreAnimationAndKeepsSpeed() {
    let motion = Timing(style: .native, distance: 1274)
    #expect(motion.duration == 0.25)
    for (t, expected) in [(0.1,0.0948),(0.25,0.4085),(0.5,0.8024),(0.75,0.9605)] {
        #expect(abs(motion.sample(at: motion.duration*t).progress - expected) < 0.001)
    }
    let speed = motion.sample(at: 0.060).velocity
    for delta in [-1000.0, 700.0, -90.0] {
        let redirected = Timing(style: .native, distance: delta, velocity: speed)
        #expect(abs(redirected.sample(at: 0).velocity - speed) < 0.0001)
        #expect(redirected.sample(at: 0).progress == 0)
        #expect(redirected.sample(at: redirected.duration).velocity == 0)
        #expect(redirected.sample(at: redirected.duration).progress == 1)
        for tick in 0...250 {
            let p = redirected.sample(at: Double(tick)/1000).progress
            #expect(p <= 1.00001)
            #expect(p * abs(delta) >= -28)
        }
    }
}

@Test func stylesRespectDurationAndReducedMotion() {
    for style in MotionStyle.allCases {
        let reduced = Timing(style: style, distance: 1274, reduceMotion: true)
        #expect(reduced.sample(at: 0).progress == 1)
        let motion = Timing(style: style, distance: -1274)
        if style == .instant {
            #expect(motion.duration == 0)
            continue
        }
        let values = (0...200).map { motion.sample(at: Double($0)*motion.duration/200).progress }
        #expect(values.first == 0)
        #expect(values.last == 1)
        #expect(zip(values,values.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 })
        #expect(Timing(style: style,speed: 1.5,distance: 1274).duration < motion.duration)
        #expect(Timing(style: style,distance: 300).duration < motion.duration)
    }
}
