import Dispatch

@MainActor
final class DeferredWork {
    typealias Action = @MainActor () -> Void
    typealias Submit = (DispatchTimeInterval, @escaping Action) -> DispatchWorkItem

    private let submit: Submit
    private var item: DispatchWorkItem?
    private var generation: UInt64 = 0

    init(submit: @escaping Submit = { delay, action in
        let item = DispatchWorkItem { MainActor.assumeIsolated { action() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }) {
        self.submit = submit
    }

    var isPending: Bool { item != nil }

    func cancel() {
        generation &+= 1
        item?.cancel()
        item = nil
    }

    func schedule(after delay: DispatchTimeInterval, _ action: @escaping Action) {
        cancel()
        let token = generation
        item = submit(delay) { [weak self] in
            guard let self, self.generation == token, self.isPending else { return }
            // A retry scheduled inside the action must remain pending after it returns.
            self.item = nil
            action()
        }
    }

    func poll(delaysMS: ArraySlice<Int>, retry: @escaping @MainActor () -> Bool) {
        guard let delay = delaysMS.first else { return }
        schedule(after: .milliseconds(delay)) { [weak self] in
            guard let self else { return }
            let token = generation
            // A check can synchronously cancel this poll or start a replacement.
            guard retry(), generation == token else { return }
            poll(delaysMS: delaysMS.dropFirst(), retry: retry)
        }
    }
}
