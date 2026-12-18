import Columns
import Testing

@Test func diagnosticCommandsRequireExactArguments() {
    #expect(DiagnosticCommand([]) == .help)
    #expect(DiagnosticCommand(["status"]) == .status)
    #expect(DiagnosticCommand(["windows"]) == .windows)
    #expect(DiagnosticCommand(["watch","1"]) == .watch(1))
    #expect(DiagnosticCommand(["performance"]) == .performance(0))
    #expect(DiagnosticCommand(["performance","120"]) == .performance(120))
    #expect(DiagnosticCommand(["test","layout"]) == .layout)
    #expect(DiagnosticCommand(["test","move","3"]) == .move(3))
    for args in [["watch"], ["watch","0"], ["watch","121"], ["performance","-1"],
                 ["performance","1.5"], ["status","extra"], ["test","move"], ["test","move","0"],
                 ["test","move","current"], ["test","move","2","3"], ["--manage"]] {
        #expect(DiagnosticCommand(args) == nil)
    }
}

@Test func diagnosticCPUUsesMachineTimebase() {
    #expect(AgentDiagnostics.cpuPercent(ticks: 24_000_000, numerator: 125, denominator: 3, seconds: 2) == 50)
    #expect(AgentDiagnostics.cpuPercent(ticks: 2_000_000_000, numerator: 1, denominator: 1, seconds: 1) == 200)
    #expect(AgentDiagnostics.cpuPercent(ticks: 0, numerator: 1, denominator: 1, seconds: 0) == nil)
    #expect(AgentDiagnostics.cpuPercent(ticks: 0, numerator: 1, denominator: 0, seconds: 1) == nil)
}

@Test func diagnosticLayoutExercisesOriginalRegression() {
    #expect(AgentDiagnostics.restoredOrder(hidden: [2,1], restored: [2,1]) == [1,2,3])
}
