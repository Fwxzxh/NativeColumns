import Foundation

public enum DiagnosticCommand: Equatable {
    case help, status, windows, watch(Int), performance(Int), layout, move(Int)

    public static let usage = [
        "help", "status", "windows", "watch SECONDS (1-120)",
        "performance [SECONDS] (1-120)", "test layout", "test move DESKTOP"
    ]

    public init?(_ args: [String]) {
        switch args {
        case [], ["help"], ["--help"]: self = .help
        case ["status"]: self = .status
        case ["windows"]: self = .windows
        case ["performance"]: self = .performance(0)
        case ["test", "layout"]: self = .layout
        default:
            guard let last = args.last, let value = Int(last), value > 0 else { return nil }
            if args == ["test", "move", last] { self = .move(value) }
            else if args == ["watch", last], value <= 120 { self = .watch(value) }
            else if args == ["performance", last], value <= 120 { self = .performance(value) }
            else { return nil }
        }
    }
}

public enum AgentDiagnostics {
    // proc_taskinfo reports Mach ticks. A fully occupied core represents 100%.
    public static func cpuPercent(ticks: UInt64, numerator: UInt32, denominator: UInt32,
                                  seconds: Double) -> Double? {
        guard seconds > 0, denominator > 0 else { return nil }
        return Double(ticks) * Double(numerator) / Double(denominator) / 1e7 / seconds
    }

    // Run the same disappearance and restoration logic as the manager, entirely in memory.
    public static func restoredOrder(hidden: [UInt32], restored: [UInt32]) -> [UInt32] {
        func member(_ id: UInt32) -> SavedWindow {
            SavedWindow(space: 1, id: id, pid: 1, launch: Date(timeIntervalSince1970: 1), frame: .zero)
        }
        var strip = Strip()
        var scan = SpaceScan()
        strip.update(windows: [1,2,3], focused: 3)
        for (index, id) in hidden.enumerated() {
            let snapshot = LayoutSnapshot(strip, members: strip.order.map(member))
            let live = strip.order.filter { $0 != id }
            for delay in [0.0, 0.21] {
                _ = scan.shouldWait(space: 1, reference: snapshot, live: live.map(member),
                                    excluding: [], now: Double(index) + delay, sameDesktop: true,
                                    existing: { [1,2,3] })
            }
            strip.update(windows: live, focused: 3)
        }
        for id in restored {
            let live = [id] + strip.order
            scan.reinsert(in: &strip, space: 1, live: live.map(member), now: 60)
            strip.update(windows: live, focused: id)
        }
        return strip.order
    }
}
