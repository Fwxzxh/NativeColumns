import Columns
import Foundation
import Testing
@testable import Preview

private func record(_ id: UInt32, pid: Int32 = 5, launch: TimeInterval = 10, space: UInt64 = 1) -> SavedWindow {
    SavedWindow(space: space, id: id, pid: pid, launch: Date(timeIntervalSince1970: launch), frame: .zero)
}

private func failureCode(_ action: () throws -> Void) -> String? {
    do { try action(); return nil }
    catch let error as AgentError { return error.error }
    catch { Issue.record("Unexpected error: \(error)"); return nil }
}

@Test func actionUsesMatchedOwnerAndRejectsReusedWindowIDs() throws {
    let original = record(7)
    let action = WindowAction(space: 1, current: true, operation: .focus(7), targets: [original])
    for changed in [record(7, pid: 8), record(7, launch: 11), record(7, space: 2)] {
        let code = failureCode {
            _ = try action.validate([("other", changed)], inspect: { _, _ in
                Issue.record("Mismatched windows must not be inspected")
                return .allowed
            }, stillActive: { true }, contains: { _ in true })
        }
        #expect(code == "window_changed")
        let valid = try action.validate([("other", changed), ("matched", original)], inspect: { _, _ in .allowed },
                                        stillActive: { true }, contains: { _ in true })
        #expect(valid[7]?.0 == "matched")
    }
}

@Test func missingAXIsToleratedOnlyOnBackgroundSpaces() {
    let window = record(2)
    for current in [true, false] {
        let action = WindowAction(space: 1, current: current, operation: .move(2, destination: 3), targets: [window])
        func check(_ status: WindowAction.Eligibility) -> String? {
            failureCode {
                _ = try action.validate([(1, window)], inspect: { _, _ in status }, stillActive: { true }, contains: { _ in true })
            }
        }
        #expect(check(.unavailableAX) == (current ? "window_changed" : nil))
        #expect(check(.rejected) == "window_changed")
    }
}

@Test func actionRechecksDesktopAndMembershipAfterInspection() {
    let windows = [record(1), record(2)]
    let action = WindowAction(space: 1, current: true, operation: .arrange(.swap(1, 2)), targets: windows)
    for active in [true, false] {
        var inspected: [UInt32] = []
        let code = failureCode {
            _ = try action.validate(windows.map { (0, $0) }, inspect: { _, item in
                inspected.append(item.id)
                return .allowed
            }, stillActive: {
                #expect(inspected == [1, 2])
                return active
            }, contains: { id in
                #expect(active)
                return id != 2
            })
        }
        #expect(code == "space_changed")
    }
}

@Test func actionRejectsDuplicateOrIncompleteTargetsAndAllowsBalance() throws {
    let window = record(1)
    for edit in [Arrangement.swap(1, 1), .swap(1, 2)] {
        let action = WindowAction(space: 1, current: true, operation: .arrange(edit),
                                  targets: edit.ids.last == 1 ? [window, window] : [window])
        let code = failureCode {
            _ = try action.validate([(0, window)], inspect: { _, _ in .allowed }, stillActive: { true }, contains: { _ in true })
        }
        #expect(code == "invalid_arguments")
    }
    let balance = WindowAction(space: 1, current: true, operation: .arrange(.balance), targets: [])
    let targets = try balance.validate([(0, window)], inspect: { _, _ in .rejected }, stillActive: { true }, contains: { _ in false })
    #expect(targets.isEmpty)
}
