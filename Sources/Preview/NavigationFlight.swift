import Columns

// AX may still report the previous window when the next arrow arrives.
// Keep only the active destination, never a list of animations to replay.
struct NavigationFlight {
    let source: SavedWindow
    let destination: SavedWindow
    let began: Double

    func anchor(focused: UInt32, space: UInt64, current: UInt32?,
                live: (SavedWindow) -> Bool, noClick: @autoclosure () -> Bool) -> UInt32? {
        guard source.space == space, destination.space == space,
              current == destination.id, focused == source.id || focused == destination.id,
              live(source), live(destination), noClick() else { return nil }
        return destination.id
    }
}
