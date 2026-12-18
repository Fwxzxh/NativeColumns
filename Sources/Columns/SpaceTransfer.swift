import Foundation

public enum SpaceTransfer {
    // Mission Control can include fullscreen tiles not in the list of normal Spaces.
    public static func destination(_ id: UInt64, spaces: [UInt64], tiles: [CGRect]) -> CGPoint? {
        guard spaces.count == tiles.count, let index = spaces.firstIndex(of: id),
              Set(spaces).count == spaces.count,
              tiles.allSatisfy({ $0.width >= 12 && $0.height >= 8 }),
              zip(tiles, tiles.dropFirst()).allSatisfy({ $0.midX < $1.minX && $0.maxX < $1.midX }) else { return nil }
        // WindowManager on macOS 27 exposes the center as AXPosition for Space tiles.
        return tiles[index].origin
    }

    public static func thumbnail(frame: CGRect, candidates: [CGRect]) -> CGPoint? {
        guard frame.width > 12, frame.height > 12 else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let matches = candidates.filter { $0.contains(center) }
        guard matches.count == 1, let tile = matches.first, frame.contains(CGPoint(x: tile.midX, y: tile.midY))
        else { return nil }
        return center
    }
}
