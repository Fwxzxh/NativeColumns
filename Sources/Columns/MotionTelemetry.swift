import Foundation

// The display link appends only raw timings. The CLI computes distributions on demand.
public struct MotionTelemetry {
    public static func gap(left: CGRect, right: CGRect, area: CGRect) -> Double? {
        // Offscreen columns are pinned to a 1–5 pt lip, not their logical X.
        guard left.intersection(area).width > 5, right.intersection(area).width > 5 else { return nil }
        return right.minX - left.maxX
    }

    public struct Write: Codable, Sendable {
        public let bundle: String
        public let operation: String
        public let ms: Double
        public let success: Bool

        public init(bundle: String, operation: String, ms: Double, success: Bool) {
            self.bundle = bundle
            self.operation = operation
            self.ms = ms
            self.success = success
        }
    }

    public struct Frame: Codable, Sendable {
        public let sequence, transition: Int
        public let intervalMs, workMs, lateMs: Double
        public let sincePreviousMs: Double?
        public let missedEstimate: Int
        public let parallel, adaptive, asynchronous: Bool?
        public let deferredPositions: Int?
        public let leadLimited: Bool?
        public let skipped: Bool
        public let writes: [Write]
    }

    public struct Distribution: Encodable {
        public let count: Int
        public let median, p95, max: Double?

        public init(_ values: [Double]) {
            let sorted = values.sorted()
            count = sorted.count
            median = sorted.isEmpty ? nil : sorted[(sorted.count - 1) / 2]
            p95 = sorted.isEmpty ? nil : sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
            max = sorted.last
        }
    }

    public struct Summary: Encodable {
        public struct Application: Encodable {
            public let writeMs: Distribution
            public let totalMs: Double
            public let failures, positions, sizes: Int
        }
        public let parallelFrames, adaptiveFrames, asyncFrames, deferredPositions, leadLimitedFrames: Int
        public let frames, transitions, skipped, late, missedEstimate: Int
        public let workMs, intervalMs, sincePreviousMs, lateMs: Distribution
        public let apps: [String: Application]

        public init(_ samples: [Frame]) {
            leadLimitedFrames = samples.filter { $0.leadLimited == true }.count
            asyncFrames = samples.filter { $0.asynchronous == true }.count
            deferredPositions = samples.reduce(0) { $0 + ($1.deferredPositions ?? 0) }
            adaptiveFrames = samples.filter { $0.adaptive == true }.count
            parallelFrames = samples.filter { $0.parallel == true }.count
            frames = samples.count
            transitions = Set(samples.map(\.transition)).count
            skipped = samples.filter(\.skipped).count
            missedEstimate = samples.reduce(0) { $0 + $1.missedEstimate }
            let rendered = samples.filter { !$0.skipped }
            late = rendered.filter { $0.lateMs > 0 }.count
            workMs = Distribution(rendered.map(\.workMs))
            lateMs = Distribution(rendered.map(\.lateMs))
            intervalMs = Distribution(samples.map(\.intervalMs))
            sincePreviousMs = Distribution(samples.compactMap(\.sincePreviousMs))
            apps = Dictionary(grouping: samples.flatMap(\.writes), by: \.bundle).mapValues { writes in
                let times = writes.map(\.ms)
                return Application(writeMs: Distribution(times), totalMs: times.reduce(0,+),
                    failures: writes.filter { !$0.success }.count,
                    positions: writes.filter { $0.operation == "position" }.count,
                    sizes: writes.filter { $0.operation == "size" }.count)
            }
        }
    }

    private var history: [Frame] = []
    private var sequence = 0
    private var transition = 0
    private var previous: Double?
    private var previousTarget: Double?
    private var writes: [Write] = []
    public private(set) var recording = false
    public init() {}

    public var frames: [Frame] {
        guard history.count == 256 else { return history }
        let index = sequence % 256
        return Array(history[index...] + history[..<index])
    }

    public mutating func beginTransition() {
        transition += 1
        previous = nil
        previousTarget = nil
    }

    private var parallel = false
    private var adaptive = false
    private var asynchronous = false
    public var leadLimited = false
    public var deferredPositions = 0
    public mutating func beginFrame(parallel: Bool = false, adaptive: Bool = false, asynchronous: Bool = false) {
        self.asynchronous = asynchronous
        leadLimited = false
        deferredPositions = 0
        self.adaptive = adaptive
        self.parallel = parallel
        recording = true
        writes.removeAll(keepingCapacity: true)
    }

    public mutating func record(_ write: Write) {
        if recording { writes.append(write) }
    }

    public mutating func endFrame(start: Double, end: Double, target: Double, interval: Double, skipped: Bool) {
        recording = false
        // Estimate missing display-link callbacks only within the same slide.
        // Variable refresh rates make this distinct from measured skipped callbacks.
        var missed = 0
        if let previousTarget, interval > 0 {
            missed = max(0, Int(((target - previousTarget) / interval).rounded()) - 1)
        }
        previousTarget = target
        let row = Frame(sequence: sequence + 1, transition: transition,
                        intervalMs: max(0, interval * 1000), workMs: max(0, (end - start) * 1000),
                        lateMs: max(0, (end - target) * 1000),
                        sincePreviousMs: previous.map { (start - $0) * 1000 },
                        missedEstimate: missed, parallel: parallel, adaptive: adaptive,
                        asynchronous: asynchronous, deferredPositions: deferredPositions,
                        leadLimited: leadLimited, skipped: skipped, writes: writes)
        previous = start
        if history.count < 256 { history.append(row) }
        else { history[sequence % 256] = row }
        sequence += 1
    }
}
