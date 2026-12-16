import Foundation

public struct OutlineCorners: Equatable, Sendable {
    // Clockwise from the top left, as returned by WindowServer.
    public let values: [CGFloat]

    public init?(_ sample: [CGFloat]) {
        guard [1, 4].contains(sample.count), sample.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        values = sample.count == 1 ? Array(repeating: sample[0], count: 4) : sample
    }

    public init(uniform: CGFloat) {
        values = Array(repeating: uniform.isFinite ? max(0, uniform) : 0, count: 4)
    }

    public func outerRadii(size: CGSize, margin: CGFloat) -> [CGFloat] {
        let limit = max(0, min(size.width, size.height) / 2)
        return values.map { $0 == 0 ? 0 : min($0, limit) + margin }
    }
}

public struct CornerCache {
    private struct Entry {
        let pid: Int32
        let size: CGSize
        let expires: TimeInterval
        let corners: OutlineCorners
    }
    private var entries: [UInt32: Entry] = [:]
    public init() {}

    public mutating func resolve(id: UInt32, pid: Int32, size: CGSize, now: TimeInterval,
                                 fallback: CGFloat, read: () -> OutlineCorners?) -> OutlineCorners {
        if let item = entries[id], item.pid == pid, item.size == size, now < item.expires {
            return item.corners
        }
        let sample = read()
        let result = sample ?? OutlineCorners(uniform: fallback)
        if entries.count >= 64 {
            entries = entries.filter { $0.value.expires > now }
            if entries.count >= 64, let victim = entries.min(by: { $0.value.expires < $1.value.expires }) {
                entries.removeValue(forKey: victim.key)
            }
        }
        entries[id] = Entry(pid: pid, size: size, expires: now + (sample == nil ? 0.4 : 3), corners: result)
        return result
    }
}
