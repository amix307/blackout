import BlackoutCore
import Foundation

/// Application-level strings for the menu bar, status lines, notices and windows.
extension Localization {
    // MARK: Window titles and header

    public var settingsWindowTitle: String { t("Blackout — настройки", "Blackout — Settings") }
    public var diagnosticsWindowTitle: String { t("Blackout — диагностика", "Blackout — Diagnostics") }
    public var settingsHeaderSubtitle: String {
        t(
            "Отключение единственного внешнего монитора: вручную, по бездействию и по строгому расписанию.",
            "Turning off the only external monitor: manually, on idle, and on a strict schedule."
        )
    }

    // MARK: Monitor status

    public func statusActive(displayName: String) -> String {
        t("Монитор: активен — \(displayName) (подтверждено)", "Monitor: active — \(displayName) (confirmed)")
    }

    public var statusSoftwareOff: String {
        t(
            "Монитор: не обнаружен (последнее подтверждённое состояние — отключён программно)",
            "Monitor: not detected (last confirmed state — turned off programmatically)"
        )
    }

    public var statusUnknown: String {
        t("Монитор: не обнаружен; состояние неизвестно", "Monitor: not detected; state unknown")
    }

    public func statusAmbiguous(count: Int) -> String {
        t(
            "Внешних мониторов: \(count) — управление не выполняется",
            "External monitors: \(count) — management is disabled")
    }

    // MARK: Last command and automation

    public var lastCommandNone: String { t("Последняя команда: не отправлялась", "Last command: none sent") }

    public func lastCommand(verb: String, displayName: String?, time: String, outcome: String) -> String {
        let name = displayName.map { " (\($0))" } ?? ""
        return t(
            "Последняя команда: \(verb)\(name) в \(time) — \(outcome)",
            "Last command: \(verb)\(name) at \(time) — \(outcome)"
        )
    }

    public func pauseUntil(time: String) -> String {
        t("Автоматика приостановлена до \(time)", "Automation paused until \(time)")
    }

    public var pauseIndefinite: String {
        t("Автоматика приостановлена до ручного возобновления", "Automation paused until resumed manually")
    }

    public func nextStrictSchedule(relative: String) -> String {
        t("Далее — строгое расписание: \(relative)", "Next — strict schedule: \(relative)")
    }

    public var nextIdleAfterException: String {
        t(
            "Далее — бездействие: после окончания исключения (полный новый тайм-аут)",
            "Next — idle: after the exception ends (full new timeout)"
        )
    }

    public var nextIdleAfterInput: String {
        t(
            "Далее — бездействие: после возобновления ввода (новый цикл)",
            "Next — idle: after input resumes (new cycle)"
        )
    }

    public func nextIdle(isNight: Bool, timeoutMinutes: Int, wait: String) -> String {
        let kind = t(isNight ? "ночное" : "обычное", isNight ? "night" : "ordinary")
        return t(
            "Далее — бездействие (\(kind), тайм-аут \(timeoutMinutes) мин): через ~\(wait)",
            "Next — idle (\(kind), timeout \(timeoutMinutes) min): in ~\(wait)"
        )
    }

    public var nextNightIdleOutsideWindow: String {
        t(
            "Далее — ночное бездействие: вне ночного интервала (обычное правило выключено)",
            "Next — night idle: outside the night interval (ordinary rule is off)"
        )
    }

    public var scheduleCannotFire: String {
        t(
            "Автоматика включена, но расписание не может сработать: выберите дни недели",
            "Automation is on, but the schedule cannot fire: select weekdays"
        )
    }

    public var automationOff: String { t("Автоматика выключена", "Automation is off") }

    // MARK: Menu

    public func turnOffMonitor(hotkey: String) -> String {
        t("Отключить монитор (\(hotkey))", "Turn Off Monitor (\(hotkey))")
    }

    public func turnOnMonitor(hotkey: String?) -> String {
        if let hotkey {
            return t("Включить монитор (\(hotkey))", "Turn On Monitor (\(hotkey))")
        }
        return t("Включить монитор", "Turn On Monitor")
    }

    public var turnOnUnavailableInfo: String {
        t(
            "Включение программно недоступно — используйте кнопку питания монитора",
            "Programmatic turn-on is unavailable — use the monitor’s power button"
        )
    }

    public var pauseAutomation: String { t("Приостановить автоматику", "Pause Automation") }
    public var pauseUntilResumed: String { t("До ручного возобновления", "Until resumed manually") }
    public var resumeAutomation: String { t("Возобновить автоматику", "Resume Automation") }
    public var menuSettings: String { t("Настройки…", "Settings…") }
    public var menuDiagnostics: String { t("Диагностика…", "Diagnostics…") }
    public var menuQuit: String { t("Выход", "Quit") }

    public func pauseDuration(minutes: Int) -> String {
        switch minutes {
        case 30: return t("30 минут", "30 minutes")
        case 60: return t("1 час", "1 hour")
        case 120: return t("2 часа", "2 hours")
        case 240: return t("4 часа", "4 hours")
        case 480: return t("8 часов", "8 hours")
        default: return t("\(minutes) мин", "\(minutes) min")
        }
    }

    // MARK: Notices and errors

    public func settingsSaveFailed(detail: String) -> String {
        t("Не удалось сохранить настройки: \(detail)", "Could not save settings: \(detail)")
    }

    public func stateSaveFailed(detail: String) -> String {
        t("Не удалось сохранить состояние: \(detail)", "Could not save state: \(detail)")
    }

    public var manualObservationUnavailable: String {
        t(
            "Не удалось получить список дисплеев — команда не отправлена.",
            "Could not read the display list — command not sent."
        )
    }

    public var manualRecoveryPending: String {
        t(
            "Сохранена цель восстановления другого монитора — сначала восстановите его.",
            "A recovery target for another monitor is pending — restore it first."
        )
    }

    public var manualOffNoTarget: String {
        t(
            "Внешний монитор не найден — команда отключения не отправлена.",
            "External monitor not found — turn-off command was not sent.")
    }

    public func foundExternalMonitors(_ count: Int) -> String {
        if language == .russian {
            let noun = plural(count, one: "внешний монитор", few: "внешних монитора", many: "внешних мониторов")
            let verb = noun == "внешний монитор" ? "Обнаружен" : "Обнаружено"
            return "\(verb) \(count) \(noun)"
        }
        let noun = plural(
            count,
            one: "external monitor",
            few: "external monitors",
            many: "external monitors",
            englishOne: "external monitor",
            englishMany: "external monitors"
        )
        return "Found \(count) \(noun)"
    }

    public func manualOffAmbiguous(count: Int) -> String {
        t(
            "\(foundExternalMonitors(count)). Приложение управляет только единственным внешним монитором — команда не отправлена.",
            "\(foundExternalMonitors(count)). The app controls only a single external monitor — command not sent."
        )
    }

    public func manualOnAmbiguous(count: Int) -> String {
        t(
            "\(foundExternalMonitors(count)) — команда включения не отправлена.",
            "\(foundExternalMonitors(count)) — turn-on command not sent."
        )
    }

    public var manualOnUnavailable: String {
        t(
            "Программное включение недоступно на этой системе — используйте кнопку питания монитора.",
            "Programmatic turn-on is unavailable on this system — use the monitor’s power button."
        )
    }

    public var manualOnNoTarget: String {
        t(
            "Нет подтверждённой цели для включения. Если монитор был выключен кнопкой питания, включите его кнопкой.",
            "There is no confirmed target to turn on. If the monitor was turned off with its power button, turn it on with that button."
        )
    }

    public var manualOnAlreadyActive: String {
        t(
            "Монитор уже активен — команда включения не требуется.",
            "The monitor is already active — no turn-on command is needed.")
    }

    public var addApplicationPanelTitle: String { t("Выберите приложение", "Choose an Application") }
    public var addApplicationPanelMessage: String {
        t(
            "Выберите .app, которое должно приостанавливать таймеры бездействия",
            "Choose an .app that should pause idle timers")
    }
    public var addApplicationPanelPrompt: String { t("Добавить", "Add") }

    public var bundleIdentifierMissing: String {
        t(
            "Не удалось определить bundle identifier выбранного приложения.",
            "Could not determine the bundle identifier of the selected application."
        )
    }

    public func applicationAlreadyAdded(identifier: String) -> String {
        t(
            "Приложение \(identifier) уже есть в списке исключений.",
            "The application \(identifier) is already in the exceptions list.")
    }

    public var launchAtLoginEnabledNotice: String {
        t(
            "Запуск при входе включён: приложение стартует при следующем входе в систему.",
            "Launch at login is on: the app will start at the next login."
        )
    }

    public var launchAtLoginDisabledNotice: String { t("Запуск при входе отключён.", "Launch at login is off.") }

    public func launchAtLoginFailed(detail: String) -> String {
        t("Не удалось изменить запуск при входе: \(detail)", "Could not change launch at login: \(detail)")
    }

    public func launchAgentUpdateFailed(detail: String) -> String {
        t("Не удалось обновить путь LaunchAgent: \(detail)", "Could not update the LaunchAgent path: \(detail)")
    }

    public func hotKeyRegistrationFailed(display: String, code: Int32) -> String {
        t(
            "Не удалось зарегистрировать горячую клавишу \(display) (код \(code)); возможно, сочетание уже занято.",
            "Could not register hotkey \(display) (code \(code)); the shortcut may already be in use."
        )
    }

    public func hotKeyRollbackFailed(display: String, code: Int32, rollbackCode: Int32) -> String {
        t(
            "Не удалось зарегистрировать горячую клавишу \(display) (код \(code)) и не удалось вернуть прежнюю (код \(rollbackCode)); прежняя клавиша сейчас не работает.",
            "Could not register hotkey \(display) (code \(code)) and could not restore the previous shortcut (code \(rollbackCode)); the previous hotkey is not active now."
        )
    }

    public func hotKeyHandlerInstallFailed(code: Int32) -> String {
        t(
            "Не удалось установить обработчик горячих клавиш (код \(code)).",
            "Could not install the hotkey event handler (code \(code))."
        )
    }

    // MARK: Diagnostics window

    public var diagnosticsViewTitle: String { t("Диагностика", "Diagnostics") }
    public var refresh: String { t("Обновить", "Refresh") }
    public var copy: String { t("Копировать", "Copy") }
}
