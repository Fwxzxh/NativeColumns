import Foundation

/// A focus change triggers one entrance, even when the next window has the same frame.
public struct FocusEntrance {
    public struct Effect {
        public let duration: Double
        public let rapid: Bool
    }
    private var last: (id: UInt32, owner: Int32, time: TimeInterval)?
    public init() {}

    public mutating func transition(id: UInt32, owner: Int32, visible: Bool, time: TimeInterval,
                                    style: MotionStyle, speed: Double, reduceMotion: Bool) -> Effect? {
        if visible, let last, last.id == id, last.owner == owner { return nil }
        let rapid = last.map { time - $0.time < 0.16 } ?? false
        last = (id, owner, time)
        guard style != .instant, !reduceMotion else { return nil }
        let base = style == .smooth ? 0.22 : 0.18
        return Effect(duration: rapid ? 0.075 : min(0.25, max(0.12, base / speed)), rapid: rapid)
    }
}
