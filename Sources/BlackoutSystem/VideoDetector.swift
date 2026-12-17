import BlackoutCore
import Foundation

public struct VideoDetectionRule: Equatable, Sendable {
    public var bundleIdentifier: String
    public var appName: String
    /// Assertion names that specifically mean video playback in this app.
    public var assertionNames: Set<String>

    public init(bundleIdentifier: String, appName: String, assertionNames: Set<String>) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.assertionNames = assertionNames
    }
}

public enum VideoDetector {
    /// Only patterns verified to distinguish video from audio-only playback are listed.
    ///
    /// Verified on this Mac:
    /// - Google Chrome: HTML5 video -> NoDisplaySleepAssertion "Video Wake Lock";
    ///   audio-only -> NoIdleSleepAssertion "Playing audio" (not matched).
    /// - Firefox: HTML5 video -> NoDisplaySleepAssertion "video-playing";
    ///   audio-only -> NoIdleSleepAssertion "audio-playing" (not matched).
    ///
    /// IINA also holds a display assertion for audio-only files ("IINA is playing video"),
    /// so it is intentionally not auto-detected here; use an application rule or manual pause.
    public static let rules: [VideoDetectionRule] = [
        VideoDetectionRule(
            bundleIdentifier: "com.google.Chrome",
            appName: "Google Chrome",
            assertionNames: ["Video Wake Lock"]
        ),
        VideoDetectionRule(
            bundleIdentifier: "org.mozilla.firefox",
            appName: "Firefox",
            assertionNames: ["video-playing"]
        ),
    ]

    public static func detect(in assertions: [PowerAssertion]) -> [IdleException] {
        var result: [IdleException] = []
        var seen = Set<String>()
        for assertion in assertions {
            let isDisplaySleepBlock =
                assertion.trueType == "PreventUserIdleDisplaySleep"
                || assertion.assertType == "NoDisplaySleepAssertion"
            guard isDisplaySleepBlock else { continue }
            guard let bundle = assertion.bundleIdentifier else { continue }
            for rule in rules
            where rule.bundleIdentifier == bundle && rule.assertionNames.contains(assertion.assertName) {
                let key = "\(rule.appName)|\(assertion.assertName)"
                if seen.insert(key).inserted {
                    result.append(.video(appName: rule.appName, assertion: assertion.assertName))
                }
            }
        }
        return result
    }
}
