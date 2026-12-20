import Dispatch
import os

/// At most one active batch per process. No backlog: the next display
/// callback recomputes the latest position for every busy process.
@MainActor public final class AsyncBatch<Job: Sendable, Output: Sendable> {
    private var active = Set<Int32>()
    private let finished = OSAllocatedUnfairLock(initialState: [(Int32, [(Job, Output)])]())
    private let group = DispatchGroup()

    public init() {}
    public func isBusy(_ pid: Int32) -> Bool { active.contains(pid) }
    public var isEmpty: Bool { active.isEmpty }

    // Completed batches remain active until the main actor collects them.
    public var hasUnfinishedWork: Bool {
        finished.withLock { $0.count } < active.count
    }

    public func submit(_ jobs: [Job], pid: (Job) -> Int32,
                       perform: @escaping @Sendable (Job) -> Output) -> Int {
        let batches = Dictionary(grouping: jobs, by: pid)
        var deferred = 0
        // Preserve leading-edge submission order and serialize same-process writes.
        var seen = Set<Int32>()
        for job in jobs {
            let key = pid(job)
            guard seen.insert(key).inserted, let batch = batches[key] else { continue }
            guard active.insert(key).inserted else { deferred += batch.count; continue }
            DispatchQueue.global(qos: .userInteractive).async(group: group) { [finished] in
                let output = batch.map { ($0, perform($0)) }
                finished.withLock { $0.append((key, output)) }
            }
        }
        return deferred
    }

    public func collect(wait: Bool = false) -> [(Job, Output)] {
        guard !active.isEmpty else { return [] }
        if wait { group.wait() }
        let results = finished.withLock { storage in
            defer { storage.removeAll(keepingCapacity: true) }
            return storage
        }
        for (key, _) in results { active.remove(key) }
        return results.flatMap { $0.1 }
    }
}
