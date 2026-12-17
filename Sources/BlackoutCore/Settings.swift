import Foundation

// MARK: - Decoding diagnostics

/// Collects non-fatal decoding problems (a field with the wrong type, an unknown enum value)
/// so the caller can report them without discarding the rest of the file.
public final class DecodeIssues: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    public init() {}

    public func add(_ message: String) {
        lock.lock()
        storage.append(message)
        lock.unlock()
    }

    public var messages: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

public enum StorageCoding {
    public static let decodeIssuesKey = CodingUserInfoKey(rawValue: "blackout.decodeIssues")!
}

// MARK: - Settings

public enum AppExceptionMode: String, Codable, CaseIterable, Sendable {
    case active
    case running

    public func title(using localization: Localization) -> String {
        switch self {
        case .active: return localization.t("пока приложение активно", "while the application is active")
        case .running: return localization.t("пока приложение запущено", "while the application is running")
        }
    }
}

public enum AutoWakeMode: String, Codable, CaseIterable, Sendable {
    case off
    case keyboard
    case keyboardAndMouse

    public func title(using localization: Localization) -> String {
        switch self {
        case .off: return localization.t("выключено", "off")
        case .keyboard: return localization.t("от клавиатуры", "keyboard")
        case .keyboardAndMouse: return localization.t("от клавиатуры и мыши", "keyboard and mouse")
        }
    }
}

/// Carbon virtual key code + Carbon modifier mask (cmdKey, shiftKey, optionKey, controlKey).
/// The display string is derived, never stored, so it cannot drift away from the key code.
public struct HotKeyConfig: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    private enum CodingKeys: String, CodingKey {
        case keyCode, modifiers
    }

    public static let modifierCommand: UInt32 = 256
    public static let modifierShift: UInt32 = 512
    public static let modifierOption: UInt32 = 2048
    public static let modifierControl: UInt32 = 4096

    /// ⌃⌥⌘M
    public static let defaultOff = HotKeyConfig(
        keyCode: 46,
        modifiers: modifierCommand | modifierOption | modifierControl
    )

    /// ⇧⌃⌥⌘M
    public static let defaultOn = HotKeyConfig(
        keyCode: 46,
        modifiers: modifierCommand | modifierShift | modifierOption | modifierControl
    )

    public func display(using localization: Localization) -> String {
        HotKeyDisplay.display(carbonModifiers: modifiers, keyCode: keyCode, localization: localization)
    }
}

public struct SelectedAppRule: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var bundleIdentifier: String
    public var name: String
    public var mode: AppExceptionMode
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        bundleIdentifier: String,
        name: String,
        mode: AppExceptionMode = .active,
        enabled: Bool = true
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.mode = mode
        self.enabled = enabled
    }
}

public struct Settings: Codable, Equatable, Sendable {
    // Language
    public var language: AppLanguage = .system

    // Manual control
    public var offHotKey: HotKeyConfig = .defaultOff
    public var enableHotKey: HotKeyConfig? = .defaultOn

    // Ordinary idle
    public var idleEnabled: Bool = false
    public var idleTimeoutMinutes: Int = 15

    // Night idle
    public var nightIdleEnabled: Bool = false
    public var nightStartMinute: Int = 0  // 00:00
    public var nightEndMinute: Int = 8 * 60  // 08:00
    public var nightTimeoutMinutes: Int = 2

    // Strict schedule
    public var scheduleEnabled: Bool = false
    public var scheduleMinuteOfDay: Int = 23 * 60  // 23:00
    /// ISO weekday numbers: 1 = Monday ... 7 = Sunday.
    public var scheduleWeekdays: Set<Int> = Set(1...7)

    // Idle exceptions
    public var videoExceptionEnabled: Bool = true
    public var callExceptionEnabled: Bool = true
    public var screenShareExceptionEnabled: Bool = true
    public var selectedAppsExceptionEnabled: Bool = true
    public var selectedApps: [SelectedAppRule] = []

    // Programmatic wake after an automatic disconnect
    public var autoWakeMode: AutoWakeMode = .off

    public init() {}

    public var idleTimeoutSeconds: TimeInterval { Double(min(max(idleTimeoutMinutes, 1), 720)) * 60 }
    public var nightTimeoutSeconds: TimeInterval { Double(min(max(nightTimeoutMinutes, 1), 720)) * 60 }

    public var hasAnyAutomaticRule: Bool {
        idleEnabled || nightIdleEnabled || scheduleEnabled
    }

    /// Whether the setting that produced an automatic command is still enabled.
    public func allowsAutomaticCommand(_ reason: CommandReason) -> Bool {
        switch reason {
        case .manual:
            return true
        case .idle:
            return idleEnabled
        case .nightIdle:
            return nightIdleEnabled
        case .strictSchedule:
            return scheduleEnabled
        case .autoWakeKeyboard:
            return autoWakeMode != .off
        case .autoWakeMouse:
            return autoWakeMode == .keyboardAndMouse
        }
    }

    private enum CodingKeys: String, CodingKey {
        case language
        case offHotKey, enableHotKey
        case idleEnabled, idleTimeoutMinutes
        case nightIdleEnabled, nightStartMinute, nightEndMinute, nightTimeoutMinutes
        case scheduleEnabled, scheduleMinuteOfDay, scheduleWeekdays
        case videoExceptionEnabled, callExceptionEnabled, screenShareExceptionEnabled
        case selectedAppsExceptionEnabled, selectedApps
        case autoWakeMode
    }

    /// Tolerant decoding: a missing or invalid field falls back to its default without
    /// resetting the rest of the file. Problems are collected in `DecodeIssues` when provided.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let issues = decoder.userInfo[StorageCoding.decodeIssuesKey] as? DecodeIssues
        let d = Settings()

        language = Self.decode(c, .language, AppLanguage.self, fallback: d.language, issues: issues)
        offHotKey = Self.decode(c, .offHotKey, HotKeyConfig.self, fallback: d.offHotKey, issues: issues)
        if c.contains(.enableHotKey) {
            do {
                enableHotKey =
                    try c.decodeNil(forKey: .enableHotKey)
                    ? nil
                    : c.decode(HotKeyConfig.self, forKey: .enableHotKey)
            } catch {
                issues?.add("enableHotKey: \(error.localizedDescription)")
                enableHotKey = d.enableHotKey
            }
        } else {
            enableHotKey = d.enableHotKey
        }
        idleEnabled = Self.decode(c, .idleEnabled, Bool.self, fallback: d.idleEnabled, issues: issues)
        idleTimeoutMinutes = Self.decode(
            c, .idleTimeoutMinutes, Int.self, fallback: d.idleTimeoutMinutes, issues: issues)
        nightIdleEnabled = Self.decode(c, .nightIdleEnabled, Bool.self, fallback: d.nightIdleEnabled, issues: issues)
        nightStartMinute = Self.decode(c, .nightStartMinute, Int.self, fallback: d.nightStartMinute, issues: issues)
        nightEndMinute = Self.decode(c, .nightEndMinute, Int.self, fallback: d.nightEndMinute, issues: issues)
        nightTimeoutMinutes = Self.decode(
            c, .nightTimeoutMinutes, Int.self, fallback: d.nightTimeoutMinutes, issues: issues)
        scheduleEnabled = Self.decode(c, .scheduleEnabled, Bool.self, fallback: d.scheduleEnabled, issues: issues)
        scheduleMinuteOfDay = Self.decode(
            c, .scheduleMinuteOfDay, Int.self, fallback: d.scheduleMinuteOfDay, issues: issues)
        scheduleWeekdays = Self.decode(
            c, .scheduleWeekdays, Set<Int>.self, fallback: d.scheduleWeekdays, issues: issues)
        videoExceptionEnabled = Self.decode(
            c, .videoExceptionEnabled, Bool.self, fallback: d.videoExceptionEnabled, issues: issues)
        callExceptionEnabled = Self.decode(
            c, .callExceptionEnabled, Bool.self, fallback: d.callExceptionEnabled, issues: issues)
        screenShareExceptionEnabled = Self.decode(
            c, .screenShareExceptionEnabled, Bool.self, fallback: d.screenShareExceptionEnabled, issues: issues
        )
        selectedAppsExceptionEnabled = Self.decode(
            c, .selectedAppsExceptionEnabled, Bool.self, fallback: d.selectedAppsExceptionEnabled, issues: issues
        )
        selectedApps = Self.decode(c, .selectedApps, [SelectedAppRule].self, fallback: d.selectedApps, issues: issues)
        autoWakeMode = Self.decode(c, .autoWakeMode, AutoWakeMode.self, fallback: d.autoWakeMode, issues: issues)
        normalize()
    }

    /// Explicit encoding keeps `"enableHotKey": null` distinguishable from a missing key,
    /// so clearing the optional hotkey survives a restart.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(language, forKey: .language)
        try c.encode(offHotKey, forKey: .offHotKey)
        try c.encode(enableHotKey, forKey: .enableHotKey)
        try c.encode(idleEnabled, forKey: .idleEnabled)
        try c.encode(idleTimeoutMinutes, forKey: .idleTimeoutMinutes)
        try c.encode(nightIdleEnabled, forKey: .nightIdleEnabled)
        try c.encode(nightStartMinute, forKey: .nightStartMinute)
        try c.encode(nightEndMinute, forKey: .nightEndMinute)
        try c.encode(nightTimeoutMinutes, forKey: .nightTimeoutMinutes)
        try c.encode(scheduleEnabled, forKey: .scheduleEnabled)
        try c.encode(scheduleMinuteOfDay, forKey: .scheduleMinuteOfDay)
        try c.encode(scheduleWeekdays.sorted(), forKey: .scheduleWeekdays)
        try c.encode(videoExceptionEnabled, forKey: .videoExceptionEnabled)
        try c.encode(callExceptionEnabled, forKey: .callExceptionEnabled)
        try c.encode(screenShareExceptionEnabled, forKey: .screenShareExceptionEnabled)
        try c.encode(selectedAppsExceptionEnabled, forKey: .selectedAppsExceptionEnabled)
        try c.encode(selectedApps, forKey: .selectedApps)
        try c.encode(autoWakeMode, forKey: .autoWakeMode)
    }

    /// Clamps and normalizes values that may have been edited by hand in settings.json.
    public mutating func normalize() {
        idleTimeoutMinutes = min(max(idleTimeoutMinutes, 1), 720)
        nightTimeoutMinutes = min(max(nightTimeoutMinutes, 1), 720)
        nightStartMinute = Schedule.normalizedMinute(nightStartMinute)
        nightEndMinute = Schedule.normalizedMinute(nightEndMinute)
        scheduleMinuteOfDay = Schedule.normalizedMinute(scheduleMinuteOfDay)
        scheduleWeekdays = scheduleWeekdays.intersection(Set(1...7))
    }

    private static func decode<T: Decodable>(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys,
        _ type: T.Type,
        fallback defaultValue: T,
        issues: DecodeIssues?
    ) -> T {
        do {
            return try container.decodeIfPresent(type, forKey: key) ?? defaultValue
        } catch {
            issues?.add("\(key.rawValue): \(error.localizedDescription)")
            return defaultValue
        }
    }
}
