import Columns

// Commit a matched set of intervals only after a successful position write.
// Async workers supply the completion timestamp, not the later collection time.
struct FirstFrameTelemetry {
    private struct Pending {
        let event, ready: Double
        let reused: Bool
        var end, tick: Double?
        var immediate = false
    }

    private struct Samples {
        var preparation = LatencyStats()
        var remainingHandler = LatencyStats()
        var callbackWait = LatencyStats()
        var callbackToWrite = LatencyStats()
        var total = LatencyStats()

        var summary: [String: [String: Double]] {
            ["eventToReady": preparation.summary, "readyToHandlerEnd": remainingHandler.summary,
             "handlerEndToTick": callbackWait.summary, "tickToWrite": callbackToWrite.summary,
             "eventToWrite": total.summary]
        }
    }

    private var pending: Pending?
    private(set) var immediateWrites = 0
    private var samples = [false: Samples(), true: Samples()]

    mutating func reset() { pending = nil }

    mutating func ready(event: Double, reused: Bool, at time: Double) {
        pending = Pending(event: event, ready: time, reused: reused)
    }

    mutating func handlerEnded(event: Double, at time: Double) {
        guard pending?.event == event else { return }
        pending?.end = time
    }

    mutating func tick(at time: Double, immediate: Bool = false) {
        guard pending?.tick == nil else { return }
        pending?.tick = time
        pending?.immediate = immediate
    }

    mutating func wrote(at time: Double) {
        defer { reset() }
        guard let p = pending, let end = p.end, let tick = p.tick,
              p.event.isFinite, time.isFinite, p.event <= p.ready, p.ready <= end,
              end <= tick, tick <= time else { return }
        if p.immediate { immediateWrites += 1 }
        samples[p.reused]?.preparation.append(p.ready - p.event)
        samples[p.reused]?.remainingHandler.append(end - p.ready)
        samples[p.reused]?.callbackWait.append(tick - end)
        samples[p.reused]?.callbackToWrite.append(time - tick)
        samples[p.reused]?.total.append(time - p.event)
    }

    var summary: [String: [String: [String: Double]]] {
        ["idle": samples[false]?.summary ?? [:], "retarget": samples[true]?.summary ?? [:]]
    }
}
