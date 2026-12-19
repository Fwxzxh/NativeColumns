import Columns
import Foundation

struct JournalStore {
    let file: URL

    func load() throws -> Journal {
        guard FileManager.default.fileExists(atPath: file.path) else { return Journal() }
        return try JSONDecoder().decode(Journal.self, from: Data(contentsOf: file))
    }

    func save(_ journal: Journal) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(journal).write(to: file, options: .atomic)
    }
}
