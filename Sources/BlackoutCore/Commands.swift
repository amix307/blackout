import Foundation

// MARK: - Commands and persisted engine state

public enum CommandAction: String, Codable, Equatable, Sendable {
    case off
    case on

    public func verb(using localization: Localization) -> String {
        self == .off ? localization.t("отключить", "turn off") : localization.t("включить", "turn on")
    }
}

public enum CommandReason: String, Codable, Equatable, Sendable {
    case manual
    case idle
    case nightIdle
    case strictSchedule
    case autoWakeKeyboard
    case autoWakeMouse

    public var isAutomatic: Bool { self != .manual }
    public var isAutomaticDisconnect: Bool {
        self == .idle || self == .nightIdle || self == .strictSchedule
    }
    public var isAutoWake: Bool { self == .autoWakeKeyboard || self == .autoWakeMouse }

    public func title(using localization: Localization) -> String {
        switch self {
        case .manual: return localization.t("вручную", "manual")
        case .idle: return localization.t("обычное бездействие", "ordinary idle")
        case .nightIdle: return localization.t("ночное бездействие", "night idle")
        case .strictSchedule: return localization.t("строгое расписание", "strict schedule")
        case .autoWakeKeyboard: return localization.t("ввод с клавиатуры", "keyboard input")
        case .autoWakeMouse: return localization.t("движение/ввод мыши", "mouse movement/input")
        }
    }
}

public struct Command: Equatable, Sendable {
    public var action: CommandAction
    public var reason: CommandReason
    public var issuedAt: Date
    /// Monitor that must be disabled (for `.off`).
    public var target: DisplayDescriptor?
    /// Previously disabled monitor that must be re-enabled (for `.on`).
    public var targetToEnable: DisplayDescriptor?

    public init(
        action: CommandAction,
        reason: CommandReason,
        issuedAt: Date,
        target: DisplayDescriptor? = nil,
        targetToEnable: DisplayDescriptor? = nil
    ) {
        self.action = action
        self.reason = reason
        self.issuedAt = issuedAt
        self.target = target
        self.targetToEnable = targetToEnable
    }
}

public enum CommandOutcome: Codable, Equatable, Sendable {
    case confirmed
    case sentUnconfirmed(String)
    case failed(String)

    public func title(using localization: Localization) -> String {
        switch self {
        case .confirmed:
            return localization.t("состояние подтверждено", "state confirmed")
        case .sentUnconfirmed(let why):
            let detail = localization.issueDetail(why)
            return localization.t(
                "команда отправлена, состояние не подтверждено: \(detail)",
                "command sent, state not confirmed: \(detail)"
            )
        case .failed(let why):
            let detail = localization.issueDetail(why)
            return localization.t("ошибка: \(detail)", "error: \(detail)")
        }
    }
}

public struct CommandRecord: Codable, Equatable, Sendable {
    public var action: CommandAction
    public var reason: CommandReason
    public var startedAt: Date
    public var finishedAt: Date
    public var outcome: CommandOutcome
    public var displayName: String?

    public init(
        action: CommandAction,
        reason: CommandReason,
        startedAt: Date,
        finishedAt: Date,
        outcome: CommandOutcome,
        displayName: String? = nil
    ) {
        self.action = action
        self.reason = reason
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.outcome = outcome
        self.displayName = displayName
    }
}

public struct PersistedEngineState: Codable, Equatable, Sendable {
    public var lastCommand: CommandRecord?
    /// Last monitor successfully disconnected by this app (or known disabled from a previous run).
    public var softwareDisabledTarget: DisplayDescriptor?
    /// Local wall-clock key "YYYY-MM-DDTHH:mm" of the last handled strict schedule occurrence.
    public var lastHandledScheduleKey: String?
    public var lastHandledScheduleAt: Date?
    public var pauseUntil: Date?
    public var pauseIndefinitely: Bool = false
    /// True after a disable command was sent but could not be confirmed while the monitor was still
    /// listed as active. Keeps the recovery target until a reliable observation resolves the state.
    public var recoveryUnconfirmed: Bool = false

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case lastCommand, softwareDisabledTarget, lastHandledScheduleKey, lastHandledScheduleAt
        case pauseUntil, pauseIndefinitely, recoveryUnconfirmed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let issues = decoder.userInfo[StorageCoding.decodeIssuesKey] as? DecodeIssues
        lastCommand = Self.decode(c, .lastCommand, CommandRecord.self, issues: issues)
        softwareDisabledTarget = Self.decode(c, .softwareDisabledTarget, DisplayDescriptor.self, issues: issues)
        lastHandledScheduleKey = Self.decode(c, .lastHandledScheduleKey, String.self, issues: issues)
        lastHandledScheduleAt = Self.decode(c, .lastHandledScheduleAt, Date.self, issues: issues)
        pauseUntil = Self.decode(c, .pauseUntil, Date.self, issues: issues)
        pauseIndefinitely = Self.decode(c, .pauseIndefinitely, Bool.self, fallback: false, issues: issues) ?? false
        recoveryUnconfirmed =
            Self.decode(c, .recoveryUnconfirmed, Bool.self, fallback: false, issues: issues) ?? false
    }

    private static func decode<T: Decodable>(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys,
        _ type: T.Type,
        fallback defaultValue: T? = nil,
        issues: DecodeIssues?
    ) -> T? {
        do {
            return try container.decodeIfPresent(type, forKey: key) ?? defaultValue
        } catch {
            issues?.add("\(key.rawValue): \(error.localizedDescription)")
            return defaultValue
        }
    }
}

public enum MonitorState: Equatable, Sendable {
    /// Target is present in the active display list and was observed just now.
    case active(DisplayDescriptor)
    /// No usable external display in the active list, and the app knows it disconnected it.
    case softwareOff
    /// No usable external display and no proof that this app disconnected it.
    case unknown
    /// More than one usable external display: refusing to guess which one to control.
    case ambiguous(count: Int)

    public var isActive: Bool {
        if case .active = self { return true }
        return false
    }

    public var isSoftwareOff: Bool {
        if case .softwareOff = self { return true }
        return false
    }
}

public enum PauseStatus: Equatable, Sendable {
    case none
    case until(Date)
    case indefinite
}

public struct ActivitySnapshot: Equatable, Sendable {
    public var lastInputAt: Date?
    public var lastKeyAt: Date?
    public var lastMouseAt: Date?

    public init(lastInputAt: Date? = nil, lastKeyAt: Date? = nil, lastMouseAt: Date? = nil) {
        self.lastInputAt = lastInputAt
        self.lastKeyAt = lastKeyAt
        self.lastMouseAt = lastMouseAt
    }
}
