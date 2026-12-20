// swiftc -O Scripts/benchmark-display-link.swift -o .build/display-link
// Optional argument: a JSON array from `NativeColumns telemetry frames`.
import AppKit
import QuartzCore

struct Distribution: Encodable {
    let count: Int
    let medianMs, p95Ms, meanMs: Double

    init(_ values: [Double]) {
        let sorted = values.sorted()
        count = sorted.count
        medianMs = sorted[(sorted.count - 1) / 2]
        p95Ms = sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
        meanMs = sorted.reduce(0, +) / Double(sorted.count)
    }
}

struct Measurement: Encodable {
    let source: String
    let callbacksPerSecond: Double
    let callbackIntervals, targetIntervals: Distribution
    let startup: Distribution?

    init(_ source: String, gaps: [Double], targets: [Double], starts: [Double] = []) {
        self.source = source
        callbackIntervals = Distribution(gaps)
        callbacksPerSecond = 1000 / callbackIntervals.meanMs
        targetIntervals = Distribution(targets)
        startup = starts.isEmpty ? nil : Distribution(starts)
    }
}

struct Frame: Decodable {
    let sincePreviousMs: Double?
    let intervalMs: Double
}

struct Report: Encodable {
    let maximumHz: Int
    let measurements: [Measurement]
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

@MainActor final class Probe: NSObject {
    private var primary: CADisplayLink?
    private var other: CADisplayLink?
    private var started = 0.0
    private var previous: Double?
    private var gaps = [Double]()
    private var targets = [Double]()
    private var firstCallbackMs: Double?
    private var measurements = [Measurement]()
    private var trial = 0
    private let screen: NSScreen
    private let hz: Int
    // Reverse the order on alternate passes. Each probe uses a new link.
    private let modes = ["default", "maximum", "pair-maximum", "pair-default"]
    private var samples: [String: (gaps: [Double], targets: [Double], starts: [Double])] = [:]

    init(screen: NSScreen) {
        self.screen = screen
        hz = screen.maximumFramesPerSecond
        super.init()
    }

    func start() {
        guard hz > 0 else { fail("No display refresh rate available.") }
        if CommandLine.arguments.count == 2 {
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
                let frames = try JSONDecoder().decode([Frame].self, from: data)
                let gaps = frames.compactMap(\.sincePreviousMs)
                guard !gaps.isEmpty, gaps.allSatisfy({ $0 > 0 }) else { fail("No valid within-transition intervals.") }
                measurements.append(Measurement("NativeColumns", gaps: gaps, targets: frames.map(\.intervalMs)))
            } catch { fail("Cannot read telemetry frames: \(error)") }
        } else if CommandLine.arguments.count != 1 { fail("Usage: display-link [frames.json]") }
        next()
    }

    private func next() {
        let round = trial / modes.count
        guard round < 6 else {
            for name in modes.map({ "short-" + $0 }) + modes.map({ "sustained-" + $0 }) {
                guard let data = samples[name], !data.gaps.isEmpty else { fail("No intervals: \(name)") }
                measurements.append(Measurement(name, gaps: data.gaps, targets: data.targets, starts: data.starts))
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            do { FileHandle.standardOutput.write(try encoder.encode(Report(maximumHz: hz, measurements: measurements))) }
            catch { fail("Cannot encode measurements: \(error)") }
            exit(0)
        }
        let i = trial % modes.count
        let mode = modes[round.isMultiple(of: 2) ? i : modes.count - 1 - i]
        guard screen.maximumFramesPerSecond == hz else { fail("Display rate changed during measurement.") }
        let duration = round < 2 ? 2.0 : 0.25
        previous = nil
        gaps.removeAll(keepingCapacity: true)
        targets.removeAll(keepingCapacity: true)
        firstCallbackMs = nil
        func makeLink() -> CADisplayLink {
            let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
            if mode.hasSuffix("maximum") {
                let rate = Float(hz)
                link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
            }
            return link
        }
        primary = makeLink()
        if mode.hasPrefix("pair-") { other = makeLink() }
        started = CACurrentMediaTime()
        primary?.add(to: .main, forMode: .common)
        other?.add(to: .main, forMode: .common)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [self] in
            primary?.invalidate()
            other?.invalidate()
            primary = nil
            other = nil
            guard let firstCallbackMs, !gaps.isEmpty else { fail("Not enough callbacks: \(mode)") }
            let key = (round < 2 ? "sustained-" : "short-") + mode
            var data = samples[key] ?? ([], [], [])
            data.gaps += gaps
            data.targets += targets
            data.starts.append(firstCallbackMs)
            samples[key] = data
            trial += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.next() }
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard link === primary else { return }
        let now = CACurrentMediaTime()
        if let previous { gaps.append((now - previous) * 1000) }
        else { firstCallbackMs = (now - started) * 1000 }
        targets.append((link.targetTimestamp - link.timestamp) * 1000)
        previous = now
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
guard NSScreen.screens.count == 1, let screen = NSScreen.screens.first else { fail("Use one display.") }
let probe = Probe(screen: screen)
DispatchQueue.main.async { probe.start() }
app.run()
