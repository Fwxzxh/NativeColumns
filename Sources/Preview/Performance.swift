import AppKit
import Columns

// Store timing summaries only. No key codes, window identifiers, or titles.
@MainActor
final class Performance {
    static let shared = Performance()
    var motion = MotionTelemetry()
    private var dispatch = LatencyStats()
    private var handler = LatencyStats()
    private var movement = LatencyStats()
    private var completed = LatencyStats()
    private var start: Double?
    private var awaitingMove = false
    private var flush: DispatchWorkItem?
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
        handler.append(ProcessInfo.processInfo.systemUptime - received)
        flush?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        flush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    func begin(_ event: Double?) {
        if start != nil { interrupted += 1 }
        start = event
        awaitingMove = event != nil
    }

    func moved(at time: Double = ProcessInfo.processInfo.systemUptime) {
        if awaitingMove, let start {
            movement.append(time - start)
            awaitingMove = false
        }
    }

    func abort() {
        if start != nil { interrupted += 1 }
        start = nil
        awaitingMove = false
    }

    func finish() {
        if let start { completed.append(ProcessInfo.processInfo.systemUptime - start) }
        start = nil
    }

    private func save() {
        let data: [String: Any] = [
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
