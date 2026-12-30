import Foundation

/// Scoped to one slide on one Space. A failed check is never cached.
struct SlideValidation {
    private var expires: [UInt32: Double] = [:]

    mutating func permits(_ id: UInt32, now: Double, final: Bool, check: () -> Bool) -> Bool {
        if !final, let deadline = expires[id], now < deadline { return true }
        guard check() else { expires[id] = nil; return false }
        expires[id] = now + 1.0 / 30
        return true
    }
}
