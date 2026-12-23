import AppKit

/// WindowServer keeps the Dock backdrop after the overview and Spaces strip
/// have gone away. A Dock window alone must never start a suspension.
struct MissionControlOverlays {
    private(set) var suspended = false
    private var clearSince: TimeInterval?
    private(set) var finishing = false

    // Only sample at frame cadence during the short exit, never while browsing.
    var retryDelay: TimeInterval { finishing || clearSince != nil ? 0.016 : 0.055 }

    mutating func shouldHideBorder(rows: [[String: Any]], screen: CGSize, now: TimeInterval,
                             bundle: (pid_t) -> String?) -> Bool {
        var backdrop = false
        for row in rows {
            guard let layer = row["kCGWindowLayer"] as? Int,
                  layer == 14 || layer == 19 || (suspended && layer == 20),
                  let pid = row["kCGWindowOwnerPID"] as? pid_t,
                  let dict = row["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: dict),
                  frame.width >= screen.width - 1, frame.height > 0 else { continue }
            if layer == 20 {
                if frame.height >= screen.height - 1, bundle(pid) == "com.apple.dock" { backdrop = true }
            } else if (layer == 14 || frame.height >= screen.height - 1),
                      bundle(pid) == "com.apple.WindowManager" {
                finishing = false
                suspended = true
                clearSince = nil
                return true
            }
        }
        guard suspended else { return false }
        if backdrop {
            // The windows have returned, but the Dock is still fading out.
            // Allow the outline and keep tracking the transition for the tabs.
            finishing = true
            clearSince = nil
            return false
        }
        // The backdrop was the last layer. Its removal confirms the exit.
        if finishing {
            finishing = false
            suspended = false
            return false
        }
        // Without that signal, confirm a clear screen on the next frame.
        let start = clearSince ?? now
        clearSince = start
        suspended = now - start < 0.015
        return suspended
    }
}
