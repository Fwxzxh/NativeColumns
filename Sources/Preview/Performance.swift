import AppKit
import Columns

// Store timing summaries only. No key codes, window identifiers, or titles.
@MainActor
final class Performance {
    static let shared = Performance()
    enum Stage: String, CaseIterable {
        case focusActivate, focusMain, focusWrite, focusRaise
        case menuUpdate
        case drain, cacheRefresh, scan, focusRead, focusApply, tabPreparation, tabTitleRead
    }

    private var stages: [Stage: LatencyStats] = [:]

    // Arrow stages are synchronous CPU/wait time, not presentation latency.
    // Title reads happen later, when a visible tab bar needs a label.
    func measure<T>(_ stage: Stage, enabled: Bool = true, _ operation: () -> T) -> T {
        guard enabled else { return operation() }
        let start = CACurrentMediaTime()
        let result = operation()
        recordStage(stage, seconds: CACurrentMediaTime() - start)
        return result
    }

    func recordStage(_ stage: Stage, seconds: Double) {
        stages[stage, default: LatencyStats()].append(seconds)
    }

    var stageSummary: [String: [String: Double]] {
        Dictionary(uniqueKeysWithValues: Stage.allCases.map { ($0.rawValue, stages[$0]?.summary ?? ["count": 0]) })
    }

    var firstFrame = FirstFrameTelemetry()
    var motion = MotionTelemetry()
    private var dispatch = LatencyStats()
    private var handler = LatencyStats()
    private var movement = LatencyStats()
    private var completed = LatencyStats()
    private var start: Double?
    private var awaitingMove = false
    private var flush: DispatchWorkItem?
    var bridgeSubmissions = 0
    var bridgeBusy = 0
    var hits = 0
    var scans = 0
    var skipped = 0
    var interrupted = 0
    var confirmations = 0
    var enhancedPauses = 0
    var enhancedRestores = 0
    var enhancedFailures = 0

    func record(event: Double, received: Double) {
        dispatch.append(received - event)
        let end = ProcessInfo.processInfo.systemUptime
        handler.append(end - received)
        firstFrame.handlerEnded(event: event, at: end)
        flush?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        flush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    func begin(_ event: Double?) {
        if start != nil { interrupted += 1 }
        firstFrame.reset()
        start = event
        awaitingMove = event != nil
    }

    func moved(at time: Double = ProcessInfo.processInfo.systemUptime) {
        if awaitingMove, let start {
            movement.append(time - start)
            firstFrame.wrote(at: time)
            awaitingMove = false
        }
    }

    func abort() {
        if start != nil { interrupted += 1 }
        firstFrame.reset()
        start = nil
        awaitingMove = false
    }

    func finish() {
        if let start { completed.append(ProcessInfo.processInfo.systemUptime - start) }
        firstFrame.reset()
        start = nil
    }

    private func save() {
        let data: [String: Any] = [
            "firstFrameMs": firstFrame.summary, "immediateStarts": firstFrame.immediateWrites,
            "bridgeSubmissions": bridgeSubmissions, "bridgeBusy": bridgeBusy,
            "stagesMs": stageSummary,
            "queueMs": dispatch.summary, "handlerMs": handler.summary,
            "firstPositionWriteMs": movement.summary, "finishedMs": completed.summary,
            "cacheHits": hits, "arrowScans": scans, "skippedFrames": skipped,
            "retargets": interrupted, "focusConfirmations": confirmations,
            "enhancedPauses": enhancedPauses, "enhancedRestores": enhancedRestores,
            "enhancedFailures": enhancedFailures
        ]
        let file = URL.cachesDirectory.appendingPathComponent("NativeColumns-navigation.json")
        try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys, .prettyPrinted]).write(to: file, options: .atomic)
    }
}
