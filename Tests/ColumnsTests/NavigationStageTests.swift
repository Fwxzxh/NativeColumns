import Foundation
import Testing
@testable import Preview

@MainActor @Test func measuredStagesAreIndependentAndExcludeDisabledCalls() throws {
    let stats = Performance()
    var calls = 0
    let result = stats.measure(.scan, enabled: false) { calls += 1; return 42 }
    #expect(result == 42)
    #expect(calls == 1)
    let missing: String? = stats.measure(.tabTitleRead) { nil }
    #expect(missing == nil)
    _ = stats.measure(.focusRead) { 7 }
    _ = stats.measure(.focusRead) { 8 }
    let summary = stats.stageSummary
    #expect(summary["scan"]?["count"] == 0)
    #expect(summary["focusRead"]?["count"] == 2)
    #expect(summary["tabTitleRead"]?["count"] == 1)
    #expect(try #require(summary["focusRead"]?["p95"]) >= 0)
    #expect(JSONSerialization.isValidJSONObject(summary))
}
