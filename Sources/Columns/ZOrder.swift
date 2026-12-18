import Foundation

/// Input is WindowServer order, nearest first. A covering rectangle is
/// geometric evidence only: the window may have transparent regions.
public struct ZOrder: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public let id: UInt32
        public let layer: Int
        public let x, y, width, height: CGFloat
        public let coveredBy: UInt32?
        public let passkeySize: Bool
    }

    public let windows: [Item]
    public let appeared, disappeared: [UInt32]

    public init(bundle: String, rows: [(id: UInt32, layer: Int, frame: CGRect)], previous: [UInt32]) {
        var items = [Item]()
        for (i, row) in rows.enumerated() {
            let f = row.frame
            let cover = rows.prefix(i).first { $0.frame.contains(f) }
            items.append(Item(id: row.id, layer: row.layer, x: f.minX, y: f.minY,
                              width: f.width, height: f.height, coveredBy: cover?.id,
                              passkeySize: WindowRules.passkeySize(bundle, f.size)))
        }
        windows = items
        let old = Set(previous)
        let current = Set(rows.map(\.id))
        appeared = rows.map(\.id).filter { !old.contains($0) }
        disappeared = previous.filter { !current.contains($0) }
    }
}
