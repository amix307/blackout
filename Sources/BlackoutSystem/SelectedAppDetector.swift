import AppKit
import BlackoutCore
import Foundation

public enum SelectedAppDetector {
    public static func runningApps() -> [RunningAppInfo] {
        let workspace = NSWorkspace.shared
        let frontmost = workspace.frontmostApplication?.bundleIdentifier
        return workspace.runningApplications.compactMap { app in
            guard let bundle = app.bundleIdentifier, !bundle.isEmpty else { return nil }
            return RunningAppInfo(
                bundleIdentifier: bundle,
                name: app.localizedName ?? bundle,
                isActive: bundle == frontmost
            )
        }
    }

    public static func detect(settings: Settings) -> [IdleException] {
        selectedAppExceptions(settings: settings, runningApps: runningApps())
    }
}
