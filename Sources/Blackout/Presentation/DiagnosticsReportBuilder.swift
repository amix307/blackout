import BlackoutCore
import BlackoutPresentation
import BlackoutSystem
import Foundation

/// Builds the full diagnostics report from explicit dependencies.
/// It performs no logic of its own: every value comes from the engine, detectors or snapshot.
@MainActor
struct DiagnosticsReportBuilder {
    let store: FileStore
    let logger: FileLogger
    let displayService: DisplayService
    let activityReader: SystemActivityReader
    let detector: ExceptionDetector
    let engine: RulesEngine
    let settings: Settings
    let localization: Localization
    let appVersion: String
    let hotKeyRegistrationError: String?

    func build(at now: Date = Date()) -> String {
        var lines: [String] = []
        lines.append(contentsOf: headerSection(now: now))
        lines.append(contentsOf: mechanismSection())
        lines.append(contentsOf: displaysSection())
        lines.append(contentsOf: rulesSection(now: now))
        lines.append(contentsOf: inputSection(now: now))
        lines.append(contentsOf: rawObservationsSection())
        lines.append(contentsOf: logSection())
        return lines.joined(separator: "\n")
    }

    // MARK: - Sections

    private func headerSection(now: Date) -> [String] {
        let loc = localization
        let offset = DateFormats.utcOffset(now)
        return [
            loc.t("BLACKOUT — ДИАГНОСТИКА", "BLACKOUT — DIAGNOSTICS"),
            loc.t("Время: ", "Time: ")
                + "\(DateFormats.full(now, localization: loc))  (\(TimeZone.current.identifier), UTC\(offset))",
            "macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)  \(loc.t("архитектура", "architecture")): \(Self.architecture)",
            "Blackout: \(appVersion)  pid: \(getpid())",
            loc.t("Каталог данных: ", "Data directory: ") + store.directoryURL.path,
            "",
        ]
    }

    private func mechanismSection() -> [String] {
        let loc = localization
        var lines: [String] = []
        lines.append(loc.t("— МЕХАНИЗМ —", "— MECHANISM —"))
        lines.append(
            loc.t("Функция: ", "Function: ") + (displayService.mechanismName ?? loc.t("не найдена", "not found")))
        lines.append(loc.t("Библиотека: ", "Library: ") + (displayService.mechanismPath ?? "—"))
        if displayService.supportsProgrammaticEnable {
            lines.append(
                loc.t("Программное включение: ", "Programmatic turn-on: ")
                    + loc.t(
                        "API доступен; результат включения подтверждается по списку активных дисплеев",
                        "API available; turn-on results are confirmed against the active display list"
                    ))
        } else {
            lines.append(loc.t("Программное включение: недоступно", "Programmatic turn-on: unavailable"))
        }
        if let error = displayService.mechanismError {
            lines.append(loc.t("Ошибка: ", "Error: ") + error)
        }
        lines.append("")
        return lines
    }

    private func displaysSection() -> [String] {
        let loc = localization
        let none = loc.t("нет", "none")
        let snapshot = displayService.snapshot()
        var lines: [String] = []
        lines.append(loc.t("— ДИСПЛЕИ (свежий снимок) —", "— DISPLAYS (fresh snapshot) —"))
        if let error = snapshot.observationError {
            lines.append(loc.displayObservationError(error))
        } else {
            lines.append(loc.t("Активные:", "Active:"))
            if snapshot.active.isEmpty { lines.append("  — " + none) }
            for display in snapshot.active {
                lines.append("  • \(DisplayTextFormatter.describe(display, using: loc))")
            }
            lines.append(loc.t("Онлайн:", "Online:"))
            if snapshot.online.isEmpty { lines.append("  — " + none) }
            for display in snapshot.online {
                lines.append("  • \(DisplayTextFormatter.describe(display, using: loc))")
            }
        }
        let status = StatusTextFormatter(localization: loc).monitorStatusLine(engine.monitorState)
        lines.append(loc.t("Состояние в движке: ", "Engine state: ") + status)
        if let stored = engine.persisted.softwareDisabledTarget {
            lines.append(
                loc.t("Сохранённая цель отключения: ", "Stored turn-off target: ")
                    + DisplayTextFormatter.describe(stored, using: loc))
            lines.append(
                loc.t("Отключение не подтверждено: ", "Turn-off unconfirmed: ")
                    + (engine.persisted.recoveryUnconfirmed ? loc.t("да", "yes") : loc.t("нет", "no")))
        } else {
            lines.append(loc.t("Сохранённая цель отключения: нет", "Stored turn-off target: none"))
        }
        lines.append("")
        return lines
    }

    private func rulesSection(now: Date) -> [String] {
        let loc = localization
        let none = loc.t("нет", "none")
        let onOff: (Bool) -> String = { $0 ? loc.t("вкл", "on") : loc.t("выкл", "off") }
        let yesNo: (Bool) -> String = { $0 ? loc.t("да", "yes") : loc.t("нет", "no") }
        var lines: [String] = []
        lines.append(loc.t("— ПРАВИЛА И ДВИЖОК —", "— RULES AND ENGINE —"))
        lines.append(
            loc.t("Настройки: ", "Settings: ")
                + loc.t("обычное бездействие", "ordinary idle")
                + "=\(onOff(settings.idleEnabled)) (\(settings.idleTimeoutMinutes) \(loc.t("мин", "min")))"
                + ", " + loc.t("ночное", "night") + "=\(onOff(settings.nightIdleEnabled)) "
                + "(\(settings.nightTimeoutMinutes) \(loc.t("мин", "min")), "
                + "\(DateFormats.hhmm(settings.nightStartMinute))–\(DateFormats.hhmm(settings.nightEndMinute)))"
                + ", " + loc.t("расписание", "schedule") + "=\(onOff(settings.scheduleEnabled)) "
                + "(\(DateFormats.hhmm(settings.scheduleMinuteOfDay)), " + loc.t("дни", "days")
                + " \(settings.scheduleWeekdays.sorted()))"
                + ", " + loc.t("автовключение", "auto-wake") + "=\(settings.autoWakeMode.title(using: loc))"
                + ", " + loc.t("язык", "language") + "=\(loc.language.rawValue)/\(settings.language.rawValue)")
        lines.append(
            loc.t("Исключения: ", "Exceptions: ")
                + loc.t("видео", "video") + "=\(onOff(settings.videoExceptionEnabled)), "
                + loc.t("звонок/микрофон", "call/microphone") + "=\(onOff(settings.callExceptionEnabled)), "
                + loc.t("демонстрация", "screen sharing") + "=\(onOff(settings.screenShareExceptionEnabled)), "
                + loc.t("приложения", "applications") + "=\(onOff(settings.selectedAppsExceptionEnabled))")
        lines.append(contentsOf: selectedAppsLines(onOff: onOff))
        let pauseText = StatusTextFormatter(localization: loc).pauseLine(engine.pauseStatus(at: now)) ?? none
        lines.append(loc.t("Пауза: ", "Pause: ") + pauseText)
        lines.append(contentsOf: lastCommandLines())
        lines.append(contentsOf: idleLines(now: now, none: none, yesNo: yesNo))
        lines.append(contentsOf: autoWakeAndHotKeyLines(now: now, none: none, yesNo: yesNo))
        lines.append("")
        return lines
    }

    private func selectedAppsLines(onOff: (Bool) -> String) -> [String] {
        let loc = localization
        guard !settings.selectedApps.isEmpty else {
            return [loc.t("Выбранные приложения: нет", "Selected applications: none")]
        }
        return settings.selectedApps.map { rule in
            "  • \(rule.name) [\(rule.bundleIdentifier)] " + loc.t("режим", "mode")
                + "=\(rule.mode.rawValue) \(onOff(rule.enabled))"
        }
    }

    private func lastCommandLines() -> [String] {
        let loc = localization
        guard let last = engine.persisted.lastCommand else {
            return [loc.t("Последняя команда: не отправлялась", "Last command: none sent")]
        }
        return [
            loc.t("Последняя команда: ", "Last command: ")
                + "\(last.action.verb(using: loc)) (\(last.reason.rawValue)) " + loc.t("в", "at")
                + " \(DateFormats.full(last.startedAt, localization: loc)) → \(DateFormats.full(last.finishedAt, localization: loc)); "
                + loc.t("результат: ", "outcome: ") + last.outcome.title(using: loc)
        ]
    }

    private func idleLines(now: Date, none: String, yesNo: (Bool) -> String) -> [String] {
        let loc = localization
        var lines: [String] = []
        let rule = engine.applicableIdleRule?.rawValue ?? none
        let timeout = engine.applicableTimeout.map { "\(Int($0)) \(loc.t("с", "s"))" } ?? none
        lines.append(
            loc.t("Ночной интервал сейчас: ", "Night interval now: ") + "\(yesNo(engine.inNightWindow)); "
                + loc.t("применимое правило: ", "applicable rule: ") + "\(rule); "
                + loc.t("тайм-аут: ", "timeout: ") + timeout)

        var idleLine =
            loc.t("Бездействие: полное ", "Idle: total ")
            + String(format: "%.1f", engine.effectiveIdle) + " " + loc.t("с", "s")
        if let timeout = engine.applicableTimeout {
            let remaining = max(0, timeout - engine.effectiveIdle)
            idleLine += loc.t(", осталось ", ", remaining ") + String(format: "%.1f", remaining) + " " + loc.t("с", "s")
        }
        idleLine += loc.t(", цикл обработан: ", ", cycle handled: ") + yesNo(engine.idleCycleCompleted)
        lines.append(idleLine)

        let active =
            engine.activeExceptions.isEmpty
            ? none
            : engine.activeExceptions.map { $0.menuReason(using: loc) }.joined(separator: " | ")
        lines.append(loc.t("Активные исключения бездействия: ", "Active idle exceptions: ") + active)

        var scheduleLine =
            loc.t("Строгое расписание: последнее обработанное событие=", "Strict schedule: last handled occurrence=")
            + (engine.persisted.lastHandledScheduleKey ?? none)
        if let at = engine.persisted.lastHandledScheduleAt {
            scheduleLine += " (\(DateFormats.full(at, localization: loc)))"
        }
        let next = engine.nextScheduleOccurrence(after: now).map { DateFormats.full($0, localization: loc) } ?? none
        scheduleLine += loc.t("; следующее=", "; next=") + next
        lines.append(scheduleLine)
        return lines
    }

    private func autoWakeAndHotKeyLines(now: Date, none: String, yesNo: (Bool) -> String) -> [String] {
        let loc = localization
        var lines: [String] = []
        let armed = engine.autoWakeArmedAt.map { DateFormats.full($0, localization: loc) } ?? "—"
        lines.append(
            loc.t("Автовключение: допустимо=", "Auto-wake: eligible=") + yesNo(engine.autoWakeEligible)
                + loc.t(", ожидает ввода после=", ", waiting for input after=") + armed
                + loc.t(", попытка использована=", ", attempt consumed=") + yesNo(engine.autoWakeConsumed))

        var hotKeyLine =
            loc.t("Горячие клавиши: отключить=", "Hotkeys: turn off=")
            + settings.offHotKey.display(using: loc)
        if let enable = settings.enableHotKey {
            hotKeyLine += loc.t(", включить=", ", turn on=") + enable.display(using: loc)
        } else {
            hotKeyLine += loc.t(", включить не задана", ", turn on not set")
        }
        hotKeyLine += loc.t("; ошибки: ", "; errors: ") + (hotKeyRegistrationError ?? none)
        lines.append(hotKeyLine)
        return lines
    }

    private func inputSection(now: Date) -> [String] {
        let loc = localization
        let ages = activityReader.ages()
        let activity = activityReader.read(now: now)
        let format = loc.t(
            "Без ввода: %.2f с; клавиатура: %.2f с; мышь: %.2f с",
            "Idle: %.2f s; keyboard: %.2f s; mouse: %.2f s"
        )
        var lines: [String] = []
        lines.append(loc.t("— ВВОД (CGEventSource) —", "— INPUT (CGEventSource) —"))
        lines.append(String(format: format, ages.input ?? -1, ages.key ?? -1, ages.mouse ?? -1))
        let lastInput = activity.lastInputAt.map { DateFormats.full($0, localization: loc) } ?? "—"
        lines.append(loc.t("Последний ввод: ", "Last input: ") + lastInput)
        lines.append("")
        return lines
    }

    private func rawObservationsSection() -> [String] {
        let loc = localization
        let none = loc.t("нет", "none")
        var lines: [String] = []
        lines.append(loc.t("— СЫРЫЕ НАБЛЮДЕНИЯ ДЕТЕКТОРОВ —", "— RAW DETECTOR OBSERVATIONS —"))
        let video = VideoDetector.rules
            .map { "\($0.appName): \($0.assertionNames.sorted().joined(separator: ", "))" }
            .joined(separator: "; ")
        lines.append(loc.t("Видео: ", "Video: ") + video)
        var seenCallNames = Set<String>()
        let callNames = CallDetector.knownApps
            .map { $0.localizedName(using: loc) }
            .filter { seenCallNames.insert($0).inserted }
        lines.append(
            loc.t("Активный микрофон считают: ", "Microphone capture candidates: ") + callNames.joined(separator: ", "))
        lines.append(
            loc.t(
                "Демонстрация экрана: Zoom CptHost (bundle us.zoom.CptHost)",
                "Screen sharing: Zoom CptHost (bundle us.zoom.CptHost)"))

        let raw = detector.diagnosticsSnapshot()
        lines.append(loc.t("Power assertions (дисплей/сон/ввод):", "Power assertions (display/sleep/input):"))
        let relevant = raw.assertions.filter { assertion in
            assertion.trueType.contains("Display") || assertion.assertType.contains("Display")
                || assertion.assertType == "NoIdleSleepAssertion" || assertion.trueType == "PreventUserIdleSystemSleep"
                || assertion.trueType == "UserIsActive"
        }
        if relevant.isEmpty { lines.append("  — " + none) }
        for assertion in relevant {
            let name = loc.t("«\(assertion.assertName)»", "“\(assertion.assertName)”")
            lines.append(
                "  • pid \(assertion.pid) \(assertion.processName) [\(assertion.bundleIdentifier ?? "?")] "
                    + "\(assertion.assertType)/\(assertion.trueType) \(name)"
            )
        }

        if CoreAudioProcessReader.isSupported {
            lines.append(
                loc.t("CoreAudio: процессы с активным микрофоном:", "CoreAudio: processes capturing microphone input:"))
            let inputs = raw.audioProcesses.filter(\.isRunningInput)
            if inputs.isEmpty { lines.append("  — " + none) }
            for process in inputs {
                let bundle = process.bundleIdentifier.isEmpty ? "?" : process.bundleIdentifier
                let app =
                    CallDetector.matchingApp(for: process.bundleIdentifier)?.localizedName(using: loc)
                    ?? loc.t("не в списке звонков", "not in the call list")
                lines.append(
                    "  • pid \(process.pid) \(bundle) input=\(process.isRunningInput) output=\(process.isRunningOutput) → \(app)"
                )
            }
        } else {
            lines.append(
                loc.t(
                    "CoreAudio: список процессов недоступен в этой версии macOS (требуется macOS 14.4+).",
                    "CoreAudio: process list is unavailable on this macOS version (macOS 14.4+ required)."
                ))
        }

        lines.append(loc.t("Активные исключения (свежий расчёт):", "Active exceptions (fresh evaluation):"))
        let fresh = detector.detect(settings: settings)
        if fresh.isEmpty { lines.append("  — " + none) }
        for exception in fresh {
            lines.append("  • \(exception.menuReason(using: loc))")
        }
        lines.append("")
        return lines
    }

    private func logSection() -> [String] {
        let loc = localization
        let tail = logger.tail(maxBytes: 12_000)
        return [
            loc.t("— ЖУРНАЛ (последние строки) —", "— LOG (last lines) —"),
            tail.isEmpty ? loc.t("(журнал пуст)", "(log is empty)") : tail,
        ]
    }

    private static var architecture: String {
        #if arch(arm64)
            return "arm64"
        #elseif arch(x86_64)
            return "x86_64"
        #else
            return "unknown"
        #endif
    }
}
