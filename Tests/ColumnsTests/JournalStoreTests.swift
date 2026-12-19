import Columns
import Foundation
import Testing
@testable import Preview

@Test func journalStoreRoundTripAndCorruptBackup() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = JournalStore(file: directory.appendingPathComponent("frames.json"))
    var journal = try store.load()
    #expect(journal.entries.isEmpty)
    let window = SavedWindow(space: 1, id: 2, pid: 3, launch: Date(timeIntervalSince1970: 100), frame: .zero)
    journal.remember(window)
    try store.save(journal)
    let restored = try store.load()
    #expect(restored.entries == [window])
    let corrupt = Data("{".utf8)
    try corrupt.write(to: store.file)
    #expect(throws: DecodingError.self) { try store.load() }
    #expect(try Data(contentsOf: store.file) == corrupt)
}
