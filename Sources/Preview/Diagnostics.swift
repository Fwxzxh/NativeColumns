import AppKit
import Columns
import SpaceBridge

@MainActor enum Diagnostics {
    typealias Object = [String: Any]
    static var now: Double { ProcessInfo.processInfo.systemUptime }
    static var manager: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "local.nativecolumns.manager")
            .first { $0.processIdentifier != getpid() && !$0.isTerminated }
    }

    static func output(_ values: Object, code: Int32 = 0) -> Never {
        var result = values
        result["ok"] = code == 0
        result["schema"] = 1
        guard let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]) else {
            print(#"{"ok":false,"schema":1,"error":"encodingFailed"}"#)
            exit(1)
        }
        FileHandle.standardOutput.write(data + Data([10]))
        exit(code)
    }

    static func fail(_ error: String) -> Never { output(["error": error], code: 1) }

    // Retain only the last request sent by the manager. A CLI probe never overwrites it.
    private static let moveFile = URL.cachesDirectory.appendingPathComponent("NativeColumns-last-move.json")
    static func recordMove(source: Desktop, destination: SpaceInfo, outcome: String, checks: Int, route: String = "bridge") {
        let record: Object = [
            "pid": getpid(), "time": Date().timeIntervalSince1970,
            "source": SpaceInfo.list().first { $0.id == source.id }?.number as Any? ?? NSNull(),
            "destination": destination.number, "outcome": outcome, "checks": checks, "route": route
        ]
        try? JSONSerialization.data(withJSONObject: record).write(to: moveFile, options: .atomic)
    }

    private static func lastMove() -> Object? {
        guard let app = manager, let launch = app.launchDate,
              let data = try? Data(contentsOf: moveFile),
              let record = try? JSONSerialization.jsonObject(with: data) as? Object,
              record["pid"] as? pid_t == app.processIdentifier,
              let time = record["time"] as? Double, time >= launch.timeIntervalSince1970 else { return nil }
        return record
    }

    static func run(_ command: DiagnosticCommand) -> Never {
        switch command {
        case .help:
            output(["commands": DiagnosticCommand.usage])
        case .status:
            guard let config = try? Configuration.load() else { fail("configurationUnreadable") }
            let spaces = SpaceInfo.list()
            let keys = NativeKeys.read()
            output(["version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "dev",
                    "os": ProcessInfo.processInfo.operatingSystemVersionString,
                    "managerPID": manager?.processIdentifier as Any? ?? NSNull(),
                    "lastManagerMove": lastMove() as Any? ?? NSNull(),
                    "cliAccessibility": AXIsProcessTrusted(), "screens": NSScreen.screens.count,
                    "moveAPIAvailable": KeyboardModel().supported, "systemKeysVerified": keys.verified,
                    "reservedSendKeys": SpaceTarget.allCases.filter { keys.reserved.contains($0.proposed) }.map(\.name),
                    "spaces": spaces.map { s -> Object in
                        ["number": s.number, "current": s.current, "mode": config.modes[s.key]?.rawValue ?? "floating"]
                    }])
        case .windows:
            let frame = snapshot()
            output(frame, code: frame["unavailable"] == nil ? 0 : 1)
        case .watch(let seconds):
            let start = now
            var changes: [Object] = []
            var last: NSDictionary?
            repeat {
                var frame = snapshot()
                if last != frame as NSDictionary {
                    last = frame as NSDictionary
                    frame["elapsedMs"] = Int((now - start) * 1000)
                    changes.append(frame)
                }
                Thread.sleep(forTimeInterval: 0.1)
            } while now - start < Double(seconds)
            output(["elapsedMs": Int((now - start) * 1000), "changes": changes])
        case .performance(let seconds): performance(seconds)
        case .layout:
            let orders: [[UInt32]] = [[1,2],[2,1]]
            var cases: [Object] = []
            var passed = true
            for hidden in orders {
                for restored in orders {
                    let order = AgentDiagnostics.restoredOrder(hidden: hidden, restored: restored)
                    if order != [1,2,3] { passed = false }
                    cases.append(["hidden": hidden, "restored": restored, "order": order])
                }
            }
            output(["test": "layout", "cases": cases], code: passed ? 0 : 1)
        case .move(let number): move(number)
        }
    }

    // Only collect geometry and numeric identifiers. No titles or screen contents.
    private static func snapshot() -> Object {
        let space = SpaceInfo.list().first(where: \.current)
        var result: Object = ["desktop": space?.number as Any? ?? NSNull()]
        guard let space else { result["unavailable"] = "noNormalDesktop"; return result }
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [Object] else { result["unavailable"] = "windowList"; return result }
        result["windows"] = rows.compactMap { row -> Object? in
            guard row["kCGWindowLayer"] as? Int == 0,
                  let id = row["kCGWindowNumber"] as? UInt32,
                  let owner = row["kCGWindowOwnerPID"] as? pid_t,
                  let bounds = row["kCGWindowBounds"] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), !rect.isEmpty else { return nil }
            return ["id": id, "pid": owner, "x": rect.minX, "y": rect.minY, "width": rect.width, "height": rect.height]
        }
        result["frontPID"] = NSWorkspace.shared.frontmostApplication?.processIdentifier as Any? ?? NSNull()
        let reading = AXIsProcessTrusted() ? Window.focusReading() : .unavailable
        switch reading {
        case .window(let id): result["focus"] = id
        case .missing: result["focus"] = NSNull()
        case .unavailable: result["focus"] = "unavailable"
        }
        if Desktop.currentID() != space.id { return ["unavailable": "desktopChanged"] }
        return result
    }

    private static func sample(_ pid: pid_t) -> (ticks: UInt64, rss: UInt64) {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { fail("processUnavailable") }
        return (info.pti_total_user + info.pti_total_system, info.pti_resident_size)
    }

    private static func performance(_ seconds: Int) -> Never {
        let app = manager
        var result: Object = [:]
        if seconds > 0 {
            guard let app else { fail("managerNotRunning") }
            let pid = app.processIdentifier
            var scale = mach_timebase_info()
            guard mach_timebase_info(&scale) == KERN_SUCCESS else { fail("clockUnavailable") }
            let start = now
            let first = sample(pid)
            var last = first
            var peak = first.rss
            repeat {
                Thread.sleep(forTimeInterval: 0.2)
                guard !app.isTerminated else { fail("managerExited") }
                last = sample(pid)
                peak = max(peak, last.rss)
            } while now - start < Double(seconds)
            let elapsed = now - start
            guard last.ticks >= first.ticks,
                  let cpu = AgentDiagnostics.cpuPercent(ticks: last.ticks - first.ticks, numerator: scale.numer,
                                                       denominator: scale.denom, seconds: elapsed)
            else { fail("invalidSample") }
            result["live"] = ["pid": pid, "seconds": elapsed, "cpuPercent": cpu, "peakResidentBytes": peak] as Object
        }
        let url = URL.cachesDirectory.appendingPathComponent("NativeColumns-navigation.json")
        result["navigation"] = NSNull()
        if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           let data = try? Data(contentsOf: url),
           let stats = try? JSONSerialization.jsonObject(with: data) as? Object {
            result["navigation"] = stats
            result["savedAt"] = ISO8601DateFormatter().string(from: date)
            result["savedSinceLaunch"] = app?.launchDate.map { date >= $0 } ?? false
        }
        output(result)
    }

    // The manager already has Accessibility access. The CLI independently checks membership.
    private static func move(_ number: Int) -> Never {
        let spaces = SpaceInfo.list()
        guard let source = spaces.first(where: \.current),
              let target = spaces.first(where: { $0.number == number }), !target.current
        else { output(["error": "invalidDestination"], code: 2) }
        let useOverview: Bool
        if #available(macOS 27, *) {
            guard manager != nil else { fail("managerNotRunning") }
            guard MissionTransfer.available else { fail("moveAPIUnavailable") }
            useOverview = true
        } else {
            guard NCMoveSupported() else { fail("moveAPIUnavailable") }
            useOverview = false
        }
        _ = NSApplication.shared
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 340),
                             styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        panel.title = "NativeColumns · Prueba de traslado"
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.managed]
        panel.level = .normal
        panel.center()
        panel.orderFrontRegardless()
        func membership() -> [UInt64]? {
            lookup(cid, 7, [NSNumber(value: panel.windowNumber)] as CFArray)?.takeRetainedValue() as? [UInt64]
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        guard panel.windowNumber > 0, membership() == [source.id], Desktop.currentID() == source.id else {
            panel.close()
            fail("sourceUnconfirmed")
        }
        let start = now
        let requested: Bool
        if useOverview {
            DistributedNotificationCenter.default().postNotificationName(MissionTransfer.probe, object: nil,
                userInfo: ["pid": getpid(), "window": panel.windowNumber, "source": source.id,
                           "target": target.id, "time": start], deliverImmediately: true)
            requested = true
        } else { requested = NCRequestMove(UInt32(panel.windowNumber), target.id) }
        var observed = membership()
        var stable = 0
        var changed = false
        while requested && now - start < (useOverview ? 5 : 3) {
            if Desktop.currentID() != source.id { changed = true; break }
            stable = observed == [target.id] ? stable + 1 : 0
            if stable >= (useOverview ? 8 : 2) { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.08))
            observed = membership()
        }
        let confirmed = stable >= (useOverview ? 8 : 2) && !changed
        var result: Object = ["test": "move", "source": source.number, "destination": number,
                              "route": useOverview ? "missionControl" : "bridge",
                              "requested": requested, "confirmed": confirmed, "elapsedMs": Int((now-start)*1000),
                              "observed": observed.map { ids in spaces.filter { ids.contains($0.id) }.map(\.number) } as Any? ?? NSNull()]
        if !confirmed {
            result["error"] = changed ? "desktopChanged" : requested ? "destinationUnconfirmed" : "requestRejected"
        }
        panel.close()
        output(result, code: confirmed ? 0 : 1)
    }
}
