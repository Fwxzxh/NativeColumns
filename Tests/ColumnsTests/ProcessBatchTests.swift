import Columns
import Testing
import os

@Test func processBatchesJoinAndMaintainPerProcessOrder() {
    let calls = OSAllocatedUnfairLock(initialState: [Int]())
    let jobs = Array(0..<100)
    let results = ProcessBatch.run(jobs, pid: { Int32($0 % 4) }) { job in
        calls.withLock { $0.append(job) }
        return job * 2
    }
    #expect(results == jobs.map { $0 * 2 })
    let completed = calls.withLock { $0 }
    for group in 0..<4 {
        #expect(completed.filter { $0 % 4 == group } == jobs.filter { $0 % 4 == group })
    }
}

@Test func emptyAndSingleProcessBatches() {
    for jobs in [[], [3, 2, 1]] {
        let output = ProcessBatch.run(jobs, pid: { _ in 1 }) { $0 }
        #expect(output == jobs)
    }
}
