import BlackoutCore
import Foundation

public struct CallApp: Equatable, Sendable {
    public let prefix: String
    public let name: String
    public let englishName: String

    public init(prefix: String, name: String, englishName: String? = nil) {
        self.prefix = prefix
        self.name = name
        self.englishName = englishName ?? name
    }

    public func localizedName(using localization: Localization) -> String {
        localization.t(name, englishName)
    }
}

public enum CallDetector {
    /// Call-capable apps. Detection means "this app is actively capturing microphone input",
    /// which is the observable sign shown in the menu.
    /// It is not a proof that a call is in progress (e.g. a voice message also captures a mic).
    public static let knownApps: [CallApp] = [
        CallApp(prefix: "com.tdesktop.Telegram", name: "Telegram"),
        CallApp(prefix: "us.zoom.", name: "Zoom"),
        CallApp(prefix: "com.google.Chrome", name: "Google Chrome"),
        CallApp(prefix: "org.mozilla.firefox", name: "Firefox"),
        CallApp(prefix: "com.apple.Safari", name: "Safari"),
        CallApp(prefix: "org.jitsi", name: "Jitsi"),
        CallApp(prefix: "ru.yandex.desktop.telemost", name: "Яндекс Телемост", englishName: "Yandex Telemost"),
        CallApp(prefix: "kontur.talk", name: "Контур.Толк", englishName: "Kontur.Talk"),
        CallApp(prefix: "com.apple.FaceTime", name: "FaceTime"),
        CallApp(prefix: "com.apple.avconferenced", name: "FaceTime"),
    ]

    public static func matchingApp(for bundleIdentifier: String) -> CallApp? {
        knownApps.first { entry in
            bundleIdentifier == entry.prefix
                || bundleIdentifier.hasPrefix(entry.prefix + ".")
                || (entry.prefix.hasSuffix(".") && bundleIdentifier.hasPrefix(entry.prefix))
        }
    }

    public static func detect(in processes: [CoreAudioProcess]) -> [IdleException] {
        var result: [IdleException] = []
        var seen = Set<String>()
        for process in processes where process.isRunningInput {
            guard let app = matchingApp(for: process.bundleIdentifier) else { continue }
            if seen.insert(app.name).inserted {
                result.append(.call(appName: app.name, englishName: app.englishName))
            }
        }
        return result
    }
}
