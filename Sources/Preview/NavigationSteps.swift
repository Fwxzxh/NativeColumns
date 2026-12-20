import Columns

// Plan against the last queued column without changing the live strip or its focus.
struct NavigationSteps {
    struct Step {
        let command: Command
        let event: Double
        let space: UInt64
        let from, to: UInt32
    }

    private var pending: [Step] = []

    mutating func append(_ command: Command, event: Double, space: UInt64, strip: Strip) {
        guard command == .left || command == .right,
              let from = pending.last?.to ?? strip.current else { return }
        var projection = strip
        guard let to = projection.navigate(command, from: from) else { return }
        pending.append(Step(command: command, event: event, space: space, from: from, to: to))
    }

    mutating func next(space: UInt64, focus: UInt32?) -> Step? {
        guard let step = pending.first else { return nil }
        guard step.space == space, step.from == focus else {
            pending.removeAll()
            return nil
        }
        return pending.removeFirst()
    }
}
