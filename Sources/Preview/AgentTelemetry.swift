import AppKit
import Columns

extension AgentCLI {
    static func telemetry(_ args: [String]) throws {
        switch args {
        case ["telemetry", "show"]:
            try emit(MotionTelemetry.Summary(ActionPort.frames()))
        case ["telemetry", "frames"]:
            try emit(ActionPort.frames())
        case ["telemetry", "reset"]:
            try emit(MotionTelemetry.Summary(ActionPort.frames(.reset)))
        default:
            guard args.prefix(2) == ["telemetry", "sample"] else { throw AgentError.usage }
            let options = try AgentOptions(args.dropFirst(2), allowed: ["--seconds"])
            guard let seconds = Int(options["--seconds"] ?? "5"), (1...30).contains(seconds) else {
                throw AgentError.usage
            }
            try sampleGaps(seconds: seconds)
        }
    }

    // Run in the CLI, never on the manager's display link. Only compare the original
    // column representatives, and reject a change in membership or order.
    private static func sampleGaps(seconds: Int) throws {
        let state = try LayoutPort.current()
        guard let desktop = Desktop.current(), desktop.id == state.space,
              let columns = state.strip?.columnInfo, columns.count >= 2 else {
            throw AgentError("layout_required", "Se necesitan dos columnas en el escritorio activo.")
        }
        let gap = try Configuration.load().gaps.spacing
        let ids = columns.map(\.selected)
        let tracked = Set(ids)
        var previous: [UInt32: CGRect] = [:]
        var values = Array(repeating: [Double](), count: ids.count - 1)
        var overlaps = Array(repeating: OverlapHistory(), count: values.count)
        var polls = 0
        let start = CACurrentMediaTime()
        while CACurrentMediaTime() - start < Double(seconds) {
            try autoreleasepool {
                guard Desktop.currentID() == state.space else { throw AgentError.changed }
                guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                        as? [[String: Any]] else {
                    throw AgentError("windows_unavailable", "No se pudo leer WindowServer.")
                }
                var current: [UInt32: CGRect] = [:]
                for row in rows {
                    guard let id = row["kCGWindowNumber"] as? UInt32, tracked.contains(id),
                          let bounds = row["kCGWindowBounds"] as? NSDictionary,
                          let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
                    current[id] = frame
                }
                let time = CACurrentMediaTime()
                for i in values.indices {
                    let a = ids[i], b = ids[i + 1]
                    let gap = current[a].flatMap { left in
                        current[b].flatMap { MotionTelemetry.gap(left: left, right: $0, area: desktop.area) }
                    }
                    overlaps[i].sample(gap: gap, at: time)
                    guard let distance = gap, let oldLeft = previous[a], let oldRight = previous[b],
                          current[a] != oldLeft || current[b] != oldRight else { continue }
                    values[i].append(distance)
                }
                previous = current
                polls += 1
            }
            Thread.sleep(forTimeInterval: 0.008)
        }
        let end = CACurrentMediaTime()
        for i in overlaps.indices { overlaps[i].sample(gap: nil, at: end) }
        let elapsed = end - start
        let final = try LayoutPort.current()
        guard state.space == final.space, columns == final.strip?.columnInfo,
              try Configuration.load().gaps.spacing == gap else {
            throw AgentError("layout_changed", "Cambió la distribución durante la medición.")
        }
        struct Pair: Encodable {
            let leftColumn, rightColumn: Int
            let gapPt, absoluteErrorPt: MotionTelemetry.Distribution
            let minGapPt: Double?
            let overlaps: Int
            let overlapDepthPt, overlapDurationMs: MotionTelemetry.Distribution
        }
        struct Report: Encodable {
            let elapsedSeconds, expectedGapPt: Double
            let polls: Int
            let pairs: [Pair]
        }
        let pairs = values.enumerated().map { index, distances in
            Pair(leftColumn: index + 1, rightColumn: index + 2,
                 gapPt: .init(distances), absoluteErrorPt: .init(distances.map { abs($0 - gap) }),
                 minGapPt: distances.min(), overlaps: distances.filter { $0 < 0 }.count,
                 overlapDepthPt: .init(overlaps[index].depths), overlapDurationMs: .init(overlaps[index].durations))
        }
        try emit(Report(elapsedSeconds: elapsed, expectedGapPt: gap, polls: polls, pairs: pairs))
    }
}
