import Foundation
import QuartzCore

public enum MotionStyle: String, CaseIterable, Sendable {
    case native = "Nativo", spring = "Spring", smooth = "Suave", instant = "Instantáneo"

    public var layerCurve: CAMediaTimingFunction? {
        switch self {
        case .native: return CAMediaTimingFunction(name: .default)
        case .smooth: return CAMediaTimingFunction(name: .easeInEaseOut)
        case .spring: return CAMediaTimingFunction(controlPoints: 0.18, 0.85, 0.24, 1)
        case .instant: return nil
        }
    }
}

public struct Timing: Sendable {
    public let style: MotionStyle
    public let duration: Double
    private let incoming: Double
    private let distance: Double

    public init(style: MotionStyle, speed: Double = 1, distance: Double,
                velocity: Double? = nil, reduceMotion: Bool = false) {
        self.style = reduceMotion ? .instant : style
        self.distance = distance
        let scale = min(1.2, max(0.72, pow(abs(distance) / 1274, 0.20)))
        let seconds = (style == .smooth ? 0.30 : 0.25) * scale / min(1.5, max(0.5, speed))
        duration = self.style == .instant || abs(distance) < 1 ? 0 : seconds
        incoming = duration > 0 ? (velocity ?? 0) * seconds / distance : 0
    }

    // Velocity is in points/second, with its sign in screen coordinates.
    public func sample(at elapsed: Double) -> (progress: Double, velocity: Double) {
        guard duration > 0, elapsed < duration else { return (1,0) }
        let t = max(0, elapsed / duration)
        let p: Double
        let slope: Double
        if style == .spring || incoming != 0 {
            // Critically damped response. Warp the tail to settle exactly at the deadline.
            let u = t + t*t*t / (1-t)
            let du = 1 + t*t*(3-2*t) / ((1-t)*(1-t))
            let k = 6.5
            let decay = exp(-k*u)
            // Limit braking travel on a reversal without discarding the initial velocity.
            let brake = max(k, incoming, abs(incoming * distance) / 75)
            let carry = incoming * exp(-brake*u)
            p = 1 - (1+k*u)*decay + carry*u
            slope = (k*k*u*decay + carry*(1-brake*u))*du
        } else if style == .native {
            (p, slope) = Self.systemCurve(t)
        } else {
            p = ScrollMotion.progress(elapsed: t * ScrollMotion.duration)
            slope = 6*t*(1-t)
        }
        return (p, slope * distance / duration)
    }

    // Spread the native curve's early speed peak over the middle of a
    // column move. Preserve the exact initial velocity on redirects.
    func columnSample(at elapsed: Double) -> (progress: Double, velocity: Double) {
        let base = sample(at: elapsed)
        guard style == .native, incoming == 0, duration > 0, elapsed < duration else { return base }
        let t = max(0, elapsed / duration)
        let smooth = t * t * (3 - 2 * t)
        let slope = 6 * t * (1 - t) * distance / duration
        return (0.4 * base.progress + 0.6 * smooth, 0.4 * base.velocity + 0.6 * slope)
    }

    private static let controls: (Double,Double,Double,Double) = {
        let function = CAMediaTimingFunction(name: .default)
        var a: [Float] = [0,0], b: [Float] = [0,0]
        function.getControlPoint(at: 1, values: &a)
        function.getControlPoint(at: 2, values: &b)
        return (Double(a[0]), Double(a[1]), Double(b[0]), Double(b[1]))
    }()

    private static func systemCurve(_ time: Double) -> (Double,Double) {
        let (x1,y1,x2,y2) = controls
        func value(_ u: Double, _ a: Double, _ b: Double) -> Double {
            let v = 1-u
            return 3*v*v*u*a + 3*v*u*u*b + u*u*u
        }
        func derivative(_ u: Double, _ a: Double, _ b: Double) -> Double {
            let v = 1-u
            return 3*(v*v*a + 2*v*u*(b-a) + u*u*(1-b))
        }
        // Core Animation's curve is parametric: first solve x(u) = time.
        var u = time
        for _ in 0..<7 {
            let error = value(u,x1,x2) - time
            if abs(error) < 1e-8 { break }
            u = min(1,max(0,u-error/derivative(u,x1,x2)))
        }
        return (value(u,y1,y2),derivative(u,y1,y2)/derivative(u,x1,x2))
    }
}
