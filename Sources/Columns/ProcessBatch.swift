import Dispatch
import os

/// One ordered batch per process. Join before returning so a replacement
/// transition can never race a previous frame's writes.
public enum ProcessBatch {
    public static func run<Job: Sendable, Result: Sendable>(
        _ jobs: [Job], pid: (Job) -> Int32, perform: @Sendable (Job) -> Result
    ) -> [Result] {
        let groups = Array(Dictionary(grouping: jobs.indices, by: { pid(jobs[$0]) }).values)
        guard groups.count > 1 else { return jobs.map(perform) }
        let results = OSAllocatedUnfairLock(initialState: [Int: Result]())
        DispatchQueue.concurrentPerform(iterations: groups.count) { group in
            let completed = groups[group].map { ($0, perform(jobs[$0])) }
            results.withLock { values in
                for (index, value) in completed { values[index] = value }
            }
        }
        return results.withLock { values in jobs.indices.map { values[$0]! } }
    }
}
