import Foundation

/// Language actually used for the interface: Russian or English.
public enum ResolvedLanguage: String, Sendable, Equatable {
    case russian = "ru"
    case english = "en"

    public var locale: Locale {
        Locale(identifier: self == .russian ? "ru_RU" : "en_US")
    }
}

/// User preference stored in settings.json. "system" follows the primary language of macOS.
public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system
    case russian = "ru"
    case english = "en"

    public func title(using localization: Localization) -> String {
        switch self {
        case .system: return localization.t("Как в системе", "Follow system")
        case .russian: return "Русский"
        case .english: return "English"
        }
    }
}

/// Immutable, explicitly passed localization.
///
/// There is no global mutable language: every layer receives the `Localization` value it
/// needs, so tests and multiple call sites cannot interfere with each other.
public struct Localization: Equatable, Sendable {
    public let language: ResolvedLanguage

    public init(language: ResolvedLanguage) {
        self.language = language
    }

    public init(preference: AppLanguage = .system, preferredLanguages: [String] = Locale.preferredLanguages) {
        self.language = Localization.resolve(preference, preferredLanguages: preferredLanguages)
    }

    public var locale: Locale { language.locale }

    public static func resolve(
        _ preference: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> ResolvedLanguage {
        switch preference {
        case .russian:
            return .russian
        case .english:
            return .english
        case .system:
            let primary = preferredLanguages.first(where: { !$0.isEmpty }) ?? "en"
            return primary.lowercased().hasPrefix("ru") ? .russian : .english
        }
    }

    /// Returns the Russian or English variant.
    public func t(_ russian: String, _ english: String) -> String {
        language == .russian ? russian : english
    }

    /// Selects the correct noun form for a count: Russian one/few/many or English singular/plural.
    public func plural(
        _ count: Int,
        one: String,
        few: String,
        many: String,
        englishOne: String? = nil,
        englishMany: String? = nil
    ) -> String {
        if language == .english {
            return count == 1 ? (englishOne ?? one) : (englishMany ?? many)
        }
        let absolute = abs(count)
        let mod100 = absolute % 100
        let mod10 = absolute % 10
        if mod10 == 1, mod100 != 11 { return one }
        if (2...4).contains(mod10), !(12...14).contains(mod100) { return few }
        return many
    }

    public func displayObservationError(_ detail: String) -> String {
        t("Не удалось получить список дисплеев: \(detail)", "Could not read the display list: \(detail)")
    }

    /// Translates a detail code stored inside `CommandOutcome`. Old state files and tests may
    /// contain free-form text: it is returned unchanged.
    public func issueDetail(_ raw: String) -> String {
        let parts = raw.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        switch parts.first ?? "" {
        case CommandIssue.displayNotFound:
            return t(
                "монитор не найден в списке активных — команда не отправлена",
                "monitor is not in the active display list — command not sent"
            )
        case CommandIssue.displayStillActive:
            return t("монитор остался в списке активных", "monitor remained in the active display list")
        case CommandIssue.displayNotAppeared:
            return t("монитор не появился в списке активных", "monitor did not appear in the active display list")
        case CommandIssue.displayIDTakenCode:
            let id = parts.count > 1 ? parts[1] : "?"
            return t(
                "display ID \(id) теперь принадлежит другому монитору — команда не отправлена",
                "display ID \(id) now belongs to another monitor — command not sent"
            )
        case CommandIssue.apiUnavailable:
            return t(
                "системная функция отключения дисплея не найдена", "system display enable/disable function not found")
        case CommandIssue.manualNoEnable:
            return t(
                "программное включение недоступно на этой системе", "programmatic turn-on is unavailable on this system"
            )
        case CommandIssue.beginFailedCode:
            let code = parts.count > 1 ? parts[1] : "?"
            return t("CGBeginDisplayConfiguration: код \(code)", "CGBeginDisplayConfiguration: code \(code)")
        case CommandIssue.completeFailedCode:
            let code = parts.count > 1 ? parts[1] : "?"
            return t("CGCompleteDisplayConfiguration: код \(code)", "CGCompleteDisplayConfiguration: code \(code)")
        case CommandIssue.configureReturnedCode:
            let name = parts.count > 1 ? parts[1] : "ConfigureDisplayEnabled"
            let code = parts.count > 2 ? parts[2] : "?"
            return t("\(name) вернула код \(code)", "\(name) returned code \(code)")
        case CommandIssue.commandNoTarget:
            return t("в команде нет целевого монитора", "the command has no target monitor")
        case CommandIssue.commandNoEnableTarget:
            return t("в команде нет монитора для включения", "the command has no monitor to turn on")
        case CommandIssue.recoveryStateSaveFailed:
            return t(
                "не удалось сохранить данные для восстановления монитора — команда не отправлена",
                "could not save monitor recovery state — command not sent"
            )
        case CommandIssue.cancelledByPause:
            return t("отменено: автоматика была приостановлена", "cancelled: automation was paused")
        case CommandIssue.displayAmbiguousCode:
            let count = parts.count > 1 ? parts[1] : "?"
            return t(
                "обнаружено несколько внешних мониторов (\(count)) — команда не отправлена",
                "several external monitors found (\(count)) — command not sent"
            )
        case CommandIssue.displayChanged:
            return t(
                "конфигурация дисплеев изменилась — команда не отправлена",
                "display topology changed — command not sent"
            )
        case CommandIssue.cancelledBySettings:
            return t(
                "отменено: соответствующее правило было выключено",
                "cancelled: the matching rule was disabled"
            )
        case CommandIssue.displayObservationFailedCode:
            let detail = parts.count > 1 ? parts[1] : "?"
            return t(
                "не удалось получить список дисплеев (\(detail)) — команда не отправлена",
                "could not read the display list (\(detail)) — command not sent"
            )
        default:
            return raw
        }
    }
}

/// Stable, language-independent detail codes for command outcomes.
/// They are translated for display by `Localization.issueDetail(_:)`.
public enum CommandIssue {
    public static let displayNotFound = "display.notFound"
    public static let displayStillActive = "display.stillActive"
    public static let displayNotAppeared = "display.notAppeared"
    public static let displayIDTakenCode = "display.idTaken"
    public static let apiUnavailable = "api.unavailable"
    public static let manualNoEnable = "manual.noEnable"
    public static let beginFailedCode = "cg.beginFailed"
    public static let completeFailedCode = "cg.completeFailed"
    public static let configureReturnedCode = "api.returned"
    public static let commandNoTarget = "command.noTarget"
    public static let commandNoEnableTarget = "command.noEnableTarget"
    public static let displayObservationFailedCode = "display.observationFailed"
    public static let recoveryStateSaveFailed = "state.recoverySaveFailed"
    public static let cancelledByPause = "command.cancelledPaused"
    public static let cancelledBySettings = "command.cancelledSettings"
    public static let displayAmbiguousCode = "display.ambiguous"
    public static let displayChanged = "display.changed"

    public static func displayIDTaken(_ id: UInt32) -> String { "\(displayIDTakenCode)|\(id)" }
    public static func beginFailed(_ code: Int32) -> String { "\(beginFailedCode)|\(code)" }
    public static func completeFailed(_ code: Int32) -> String { "\(completeFailedCode)|\(code)" }
    public static func configureReturned(_ name: String, _ code: Int32) -> String {
        "\(configureReturnedCode)|\(name)|\(code)"
    }
    public static func displayObservationFailed(_ detail: String) -> String {
        "\(displayObservationFailedCode)|\(detail)"
    }
    public static func displayAmbiguous(_ count: Int) -> String {
        "\(displayAmbiguousCode)|\(count)"
    }
}
