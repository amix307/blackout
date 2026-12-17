import BlackoutCore
import Foundation

public enum ScreenShareDetector {
    /// Verified supported case: Zoom's screen-sharing helper process `CptHost`.
    /// Other apps/browsers are not guessed; use an application exception or manual pause there.
    public static let zoomScreenShareBundleID = "us.zoom.CptHost"

    public static func detect(runningBundleIDs: Set<String>) -> [IdleException] {
        if runningBundleIDs.contains(zoomScreenShareBundleID) {
            return [.screenShare(appName: "Zoom", process: "CptHost")]
        }
        return []
    }
}
