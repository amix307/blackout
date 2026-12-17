import Foundation

// MARK: - Idle exceptions

public struct RunningAppInfo: Equatable, Sendable {
    public var bundleIdentifier: String
    public var name: String
    public var isActive: Bool

    public init(bundleIdentifier: String, name: String, isActive: Bool) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.isActive = isActive
    }
}

public enum IdleException: Equatable, Sendable {
    case video(appName: String, assertion: String)
    case call(appName: String, englishName: String)
    case screenShare(appName: String, process: String)
    case selectedApp(name: String, bundleID: String, mode: AppExceptionMode)

    public func categoryTitle(using localization: Localization) -> String {
        switch self {
        case .video: return localization.t("Видео", "Video")
        case .call: return localization.t("Активный микрофон", "Active microphone")
        case .screenShare: return localization.t("Демонстрация экрана", "Screen sharing")
        case .selectedApp: return localization.t("Выбранное приложение", "Selected application")
        }
    }

    /// Wording describes the actually observed sign, not an inferred user activity.
    public func menuReason(using localization: Localization) -> String {
        switch self {
        case .video(let appName, let assertion):
            return localization.t(
                "Таймер приостановлен: видео — \(appName) — «\(assertion)»",
                "Timer paused: video — \(appName) — “\(assertion)”"
            )
        case .call(let appName, let englishName):
            let name = localization.t(appName, englishName)
            return localization.t(
                "Таймер приостановлен: активный микрофон — \(name)",
                "Timer paused: active microphone — \(name)"
            )
        case .screenShare(let appName, let process):
            return localization.t(
                "Таймер приостановлен: демонстрация экрана — \(appName) (процесс \(process))",
                "Timer paused: screen sharing — \(appName) (\(process) process)"
            )
        case .selectedApp(let name, _, let mode):
            switch mode {
            case .active:
                return localization.t(
                    "Таймер приостановлен: выбранное приложение — \(name) (активно)",
                    "Timer paused: selected application — \(name) (active)"
                )
            case .running:
                return localization.t(
                    "Таймер приостановлен: выбранное приложение — \(name) (запущено)",
                    "Timer paused: selected application — \(name) (running)"
                )
            }
        }
    }
}

public func filterExceptions(_ raw: [IdleException], settings: Settings) -> [IdleException] {
    var result: [IdleException] = []
    for exception in raw {
        let enabled: Bool
        switch exception {
        case .video:
            enabled = settings.videoExceptionEnabled
        case .call:
            enabled = settings.callExceptionEnabled
        case .screenShare:
            enabled = settings.screenShareExceptionEnabled
        case .selectedApp(_, let bundleID, let mode):
            enabled =
                settings.selectedAppsExceptionEnabled
                && settings.selectedApps.contains {
                    $0.enabled && $0.bundleIdentifier == bundleID && $0.mode == mode
                }
        }
        if enabled, !result.contains(exception) {
            result.append(exception)
        }
    }
    return result
}

/// Pure evaluation of selected-app rules. `isActive` means frontmost application.
public func selectedAppExceptions(settings: Settings, runningApps: [RunningAppInfo]) -> [IdleException] {
    guard settings.selectedAppsExceptionEnabled else { return [] }
    let byBundle = Dictionary(grouping: runningApps.filter { !$0.bundleIdentifier.isEmpty }, by: \.bundleIdentifier)
    var result: [IdleException] = []
    for rule in settings.selectedApps where rule.enabled {
        guard let apps = byBundle[rule.bundleIdentifier], !apps.isEmpty else { continue }
        switch rule.mode {
        case .running:
            result.append(.selectedApp(name: rule.name, bundleID: rule.bundleIdentifier, mode: .running))
        case .active:
            if apps.contains(where: \.isActive) {
                result.append(.selectedApp(name: rule.name, bundleID: rule.bundleIdentifier, mode: .active))
            }
        }
    }
    return result
}
