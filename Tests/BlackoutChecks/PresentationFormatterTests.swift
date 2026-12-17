import BlackoutCore
import BlackoutPresentation
import Foundation

final class PresentationFormatterTests: TestCase {
    private let ru = Localization(language: .russian)
    private let en = Localization(language: .english)

    private func noonToday() -> Date {
        let calendar = Calendar.autoupdatingCurrent
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
    }

    @objc func testDurationAndClockFormatting() {
        XCTAssertEqual(DateFormats.duration(5, localization: ru), "5 с")
        XCTAssertEqual(DateFormats.duration(5, localization: en), "5 s")
        XCTAssertEqual(DateFormats.duration(60, localization: ru), "1 мин")
        XCTAssertEqual(DateFormats.duration(60, localization: en), "1 min")
        XCTAssertEqual(DateFormats.duration(90, localization: ru), "1 мин 30 с")
        XCTAssertEqual(DateFormats.duration(90, localization: en), "1 min 30 s")
        XCTAssertEqual(DateFormats.duration(3600, localization: ru), "1 ч")
        XCTAssertEqual(DateFormats.duration(3600, localization: en), "1 h")
        XCTAssertEqual(DateFormats.duration(5400, localization: ru), "1 ч 30 мин")
        XCTAssertEqual(DateFormats.duration(5400, localization: en), "1 h 30 min")
        XCTAssertEqual(DateFormats.duration(0.2, localization: en), "1 s")
        XCTAssertEqual(DateFormats.hhmm(0), "00:00")
        XCTAssertEqual(DateFormats.hhmm(23 * 60 + 59), "23:59")
        XCTAssertEqual(DateFormats.hhmm(1440 + 65), "01:05")
        XCTAssertEqual(DateFormats.hhmm(-1), "23:59")
    }

    @objc func testRelativeDateFormatting() {
        let calendar = Calendar.autoupdatingCurrent
        let now = noonToday()
        let soon = now.addingTimeInterval(3_600)
        XCTAssertTrue(DateFormats.relative(soon, now: now, localization: ru).hasPrefix("сегодня в "))
        XCTAssertTrue(DateFormats.relative(soon, now: now, localization: en).hasPrefix("today at "))

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        XCTAssertTrue(DateFormats.relative(tomorrow, now: now, localization: ru).hasPrefix("завтра в "))
        XCTAssertTrue(DateFormats.relative(tomorrow, now: now, localization: en).hasPrefix("tomorrow at "))

        let nextWeek = calendar.date(byAdding: .day, value: 5, to: now)!
        let ruWeek = DateFormats.relative(nextWeek, now: now, localization: ru)
        let enWeek = DateFormats.relative(nextWeek, now: now, localization: en)
        XCTAssertTrue(ruWeek.contains(" в "))
        XCTAssertTrue(enWeek.contains(" at "))
        XCTAssertNotEqual(ruWeek, enWeek)
    }

    @objc func testMonitorStatusAndLastCommandLines() {
        let formatterRu = StatusTextFormatter(localization: ru)
        let formatterEn = StatusTextFormatter(localization: en)

        XCTAssertEqual(
            formatterRu.monitorStatusLine(.active(Fixtures.monitor)), "Монитор: активен — 34R83Q (подтверждено)")
        XCTAssertEqual(formatterEn.monitorStatusLine(.active(Fixtures.monitor)), "Monitor: active — 34R83Q (confirmed)")
        XCTAssertEqual(
            formatterEn.monitorStatusLine(.active(Fixtures.dummy)), "Monitor: active — monitor 16 (confirmed)")
        XCTAssertEqual(
            formatterRu.monitorStatusLine(.softwareOff),
            "Монитор: не обнаружен (последнее подтверждённое состояние — отключён программно)")
        XCTAssertEqual(
            formatterEn.monitorStatusLine(.softwareOff),
            "Monitor: not detected (last confirmed state — turned off programmatically)")
        XCTAssertEqual(formatterRu.monitorStatusLine(.unknown), "Монитор: не обнаружен; состояние неизвестно")
        XCTAssertEqual(
            formatterEn.monitorStatusLine(.ambiguous(count: 2)), "External monitors: 2 — management is disabled")

        XCTAssertEqual(formatterRu.lastCommandLine(nil), "Последняя команда: не отправлялась")
        XCTAssertEqual(formatterEn.lastCommandLine(nil), "Last command: none sent")

        let at = makeDate(2026, 12, 16, 10, 42, 1)
        let confirmed = CommandRecord(
            action: .off, reason: .manual, startedAt: at, finishedAt: at.addingTimeInterval(0.2),
            outcome: .confirmed, displayName: "34R83Q"
        )
        let ruLine = formatterRu.lastCommandLine(confirmed)
        XCTAssertEqual(
            ruLine,
            "Последняя команда: отключить (34R83Q) в \(DateFormats.time(at, localization: ru)) — состояние подтверждено"
        )
        let enLine = formatterEn.lastCommandLine(confirmed)
        XCTAssertEqual(
            enLine, "Last command: turn off (34R83Q) at \(DateFormats.time(at, localization: en)) — state confirmed")

        let failed = CommandRecord(
            action: .on, reason: .autoWakeKeyboard, startedAt: at, finishedAt: at.addingTimeInterval(2),
            outcome: .failed(CommandIssue.displayNotAppeared), displayName: nil
        )
        XCTAssertTrue(formatterRu.lastCommandLine(failed).contains("команда: включить в"))
        XCTAssertTrue(formatterRu.lastCommandLine(failed).contains("монитор не появился в списке активных"))
        XCTAssertTrue(formatterEn.lastCommandLine(failed).contains("turn on at"))
        XCTAssertTrue(formatterEn.lastCommandLine(failed).contains("monitor did not appear in the active display list"))
    }

    @objc func testPauseLines() {
        let formatterRu = StatusTextFormatter(localization: ru)
        let formatterEn = StatusTextFormatter(localization: en)
        XCTAssertNil(formatterRu.pauseLine(.none))
        let until = makeDate(2026, 12, 16, 11, 30, 0)
        XCTAssertEqual(
            formatterRu.pauseLine(.until(until)),
            "Автоматика приостановлена до \(DateFormats.time(until, localization: ru))"
        )
        XCTAssertEqual(
            formatterEn.pauseLine(.until(until)),
            "Automation paused until \(DateFormats.time(until, localization: en))"
        )
        XCTAssertEqual(formatterRu.pauseLine(.indefinite), "Автоматика приостановлена до ручного возобновления")
        XCTAssertEqual(formatterEn.pauseLine(.indefinite), "Automation paused until resumed manually")
    }

    @objc func testAutomationLines() {
        let calendar = Calendar.autoupdatingCurrent
        let now = noonToday()
        let formatterRu = StatusTextFormatter(localization: ru)
        let formatterEn = StatusTextFormatter(localization: en)
        let snapshot = Fixtures.active
        let activity = ActivitySnapshot(lastInputAt: now, lastKeyAt: now, lastMouseAt: now)

        // Everything off.
        var settings = Settings()
        var engine = RulesEngine(settings: settings, now: now)
        _ = engine.tick(now: now, snapshot: snapshot, activity: activity)
        XCTAssertEqual(
            formatterRu.automationLines(settings: settings, engine: engine, at: now), ["Автоматика выключена"])
        XCTAssertEqual(formatterEn.automationLines(settings: settings, engine: engine, at: now), ["Automation is off"])

        // Strict schedule enabled: next occurrence today at 23:00 (all weekdays selected by default).
        settings = Settings()
        settings.scheduleEnabled = true
        engine = RulesEngine(settings: settings, now: now)
        _ = engine.tick(now: now, snapshot: snapshot, activity: activity)
        XCTAssertEqual(
            formatterRu.automationLines(settings: settings, engine: engine, at: now),
            ["Далее — строгое расписание: сегодня в 23:00"]
        )
        XCTAssertEqual(
            formatterEn.automationLines(settings: settings, engine: engine, at: now),
            ["Next — strict schedule: today at 23:00"]
        )

        // Schedule enabled but no weekdays selected.
        settings.scheduleWeekdays = []
        engine = RulesEngine(settings: settings, now: now)
        _ = engine.tick(now: now, snapshot: snapshot, activity: activity)
        XCTAssertEqual(
            formatterRu.automationLines(settings: settings, engine: engine, at: now), [ru.scheduleCannotFire])
        XCTAssertEqual(
            formatterEn.automationLines(settings: settings, engine: engine, at: now), [en.scheduleCannotFire])

        // Schedule enabled without weekdays warns even when an idle rule is also active.
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 15
        engine = RulesEngine(settings: settings, now: now)
        _ = engine.tick(now: now, snapshot: snapshot, activity: activity)
        XCTAssertEqual(
            formatterRu.automationLines(settings: settings, engine: engine, at: now),
            ["Далее — бездействие (обычное, тайм-аут 15 мин): через ~15 мин", ru.scheduleCannotFire]
        )

        // Ordinary idle counting down: 15 min timeout at idle 0.
        settings = Settings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 15
        engine = RulesEngine(settings: settings, now: now)
        _ = engine.tick(now: now, snapshot: snapshot, activity: activity)
        XCTAssertEqual(
            formatterRu.automationLines(settings: settings, engine: engine, at: now),
            ["Далее — бездействие (обычное, тайм-аут 15 мин): через ~15 мин"]
        )
        XCTAssertEqual(
            formatterEn.automationLines(settings: settings, engine: engine, at: now),
            ["Next — idle (ordinary, timeout 15 min): in ~15 min"]
        )

        // Active exception pauses the idle countdown.
        engine = RulesEngine(settings: settings, now: now)
        _ = engine.tick(
            now: now,
            snapshot: snapshot,
            activity: activity,
            rawExceptions: [.video(appName: "Google Chrome", assertion: "Video Wake Lock")]
        )
        XCTAssertEqual(
            formatterRu.automationLines(settings: settings, engine: engine, at: now), [ru.nextIdleAfterException])
        XCTAssertEqual(
            formatterEn.automationLines(settings: settings, engine: engine, at: now), [en.nextIdleAfterException])

        // Idle cycle already handled after a manual turn-off.
        settings = Settings()
        settings.idleEnabled = true
        engine = RulesEngine(settings: settings, now: now)
        _ = engine.tick(now: now, snapshot: snapshot, activity: activity)
        _ = engine.manualOff(now: now, snapshot: snapshot)
        XCTAssertEqual(
            formatterRu.automationLines(settings: settings, engine: engine, at: now), [ru.nextIdleAfterInput])

        // Night rule alone, daytime: nothing is counting down until the night interval.
        settings = Settings()
        settings.nightIdleEnabled = true
        settings.nightStartMinute = 0
        settings.nightEndMinute = 8 * 60
        engine = RulesEngine(settings: settings, now: now)
        _ = engine.tick(now: now, snapshot: snapshot, activity: activity)
        XCTAssertFalse(engine.inNightWindow)
        XCTAssertNil(engine.applicableTimeout)
        XCTAssertEqual(
            formatterRu.automationLines(settings: settings, engine: engine, at: now), [ru.nextNightIdleOutsideWindow])
        XCTAssertEqual(
            formatterEn.automationLines(settings: settings, engine: engine, at: now), [en.nextNightIdleOutsideWindow])

        // Night rule inside its interval uses the night timeout.
        let nightNow = calendar.date(bySettingHour: 2, minute: 0, second: 0, of: Date()) ?? now
        let nightActivity = ActivitySnapshot(lastInputAt: nightNow, lastKeyAt: nightNow, lastMouseAt: nightNow)
        engine = RulesEngine(settings: settings, now: nightNow)
        _ = engine.tick(now: nightNow, snapshot: snapshot, activity: nightActivity)
        XCTAssertTrue(engine.inNightWindow)
        XCTAssertEqual(engine.applicableIdleRule, .night)
        XCTAssertTrue(
            formatterRu.automationLines(settings: settings, engine: engine, at: nightNow).first?.contains(
                "(ночное, тайм-аут 2 мин)") ?? false)
        XCTAssertTrue(
            formatterEn.automationLines(settings: settings, engine: engine, at: nightNow).first?.contains(
                "(night, timeout 2 min)") ?? false)
    }

    @objc func testApplicationStringsAndPlurals() {
        XCTAssertNotEqual(ru.settingsLanguageTitle, en.settingsLanguageTitle)
        XCTAssertNotEqual(ru.settingsManualTitle, en.settingsManualTitle)
        XCTAssertNotEqual(ru.settingsExceptionsTitle, en.settingsExceptionsTitle)
        XCTAssertNotEqual(ru.settingsScheduleTitle, en.settingsScheduleTitle)
        XCTAssertTrue(ru.settingsScheduleCaption.contains(TimeZone.current.identifier))
        XCTAssertTrue(en.settingsScheduleCaption.contains(TimeZone.current.identifier))
        XCTAssertTrue(
            ru.settingsMechanismCaption(mechanismName: "SLSConfigureDisplayEnabled").contains(
                "SLSConfigureDisplayEnabled"))
        XCTAssertTrue(en.settingsLoginCaption(agentPath: "/tmp/agent.plist").contains("/tmp/agent.plist"))
        XCTAssertEqual(ru.weekdayShortNames, ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"])
        XCTAssertEqual(en.weekdayShortNames, ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])

        XCTAssertEqual(ru.foundExternalMonitors(1), "Обнаружен 1 внешний монитор")
        XCTAssertEqual(ru.foundExternalMonitors(2), "Обнаружено 2 внешних монитора")
        XCTAssertEqual(ru.foundExternalMonitors(5), "Обнаружено 5 внешних мониторов")
        XCTAssertEqual(ru.foundExternalMonitors(11), "Обнаружено 11 внешних мониторов")
        XCTAssertEqual(ru.foundExternalMonitors(21), "Обнаружен 21 внешний монитор")
        XCTAssertEqual(ru.foundExternalMonitors(22), "Обнаружено 22 внешних монитора")
        XCTAssertEqual(en.foundExternalMonitors(1), "Found 1 external monitor")
        XCTAssertEqual(en.foundExternalMonitors(2), "Found 2 external monitors")
        XCTAssertEqual(en.foundExternalMonitors(0), "Found 0 external monitors")

        XCTAssertEqual(ru.pauseDuration(minutes: 30), "30 минут")
        XCTAssertEqual(en.pauseDuration(minutes: 30), "30 minutes")
        XCTAssertEqual(ru.pauseDuration(minutes: 120), "2 часа")
        XCTAssertEqual(en.pauseDuration(minutes: 120), "2 hours")
        XCTAssertTrue(ru.turnOffMonitor(hotkey: "⌃⌥⌘M").contains("⌃⌥⌘M"))
        XCTAssertTrue(en.turnOnMonitor(hotkey: nil) == "Turn On Monitor")
        XCTAssertTrue(ru.hotKeyRegistrationFailed(display: "⌘M", code: -9878).contains("-9878"))
        XCTAssertTrue(en.hotKeyHandlerInstallFailed(code: -1).contains("-1"))
        let rollback = en.hotKeyRollbackFailed(display: "⇧⌃⌥⌘M", code: -9878, rollbackCode: -9879)
        XCTAssertTrue(rollback.contains("⇧⌃⌥⌘M"))
        XCTAssertTrue(rollback.contains("-9878"))
        XCTAssertTrue(rollback.contains("-9879"))
        XCTAssertTrue(rollback.contains("not active"))
    }

    @objc func testCLIStrings() {
        XCTAssertTrue(ru.cliUsage.contains("test-cycle"))
        XCTAssertTrue(en.cliUsage.contains("test-cycle"))
        XCTAssertTrue(ru.cliUsage.contains(" help "))
        XCTAssertTrue(en.cliUsage.contains(" help "))
        XCTAssertTrue(ru.cliArgumentError(.unknownCommand("x")).contains("x"))
        XCTAssertTrue(en.cliArgumentError(.unknownCommand("x")).contains("Unknown command"))
        XCTAssertTrue(en.cliArgumentError(.unknownOption("--bad")).contains("--bad"))
        XCTAssertTrue(ru.cliArgumentError(.missingValue("--seconds")).contains("--seconds"))
        XCTAssertTrue(en.cliArgumentError(.invalidNumber(option: "--seconds", value: "abc")).contains("abc"))
        XCTAssertTrue(ru.cliArgumentError(.outOfRange(option: "--seconds", minimum: 1)).contains("1"))
        XCTAssertTrue(en.cliArgumentError(.outOfRange(option: "--off-seconds", minimum: 1)).contains("1"))
        XCTAssertTrue(en.cliArgumentError(.exceedsMaximum(option: "--seconds", maximum: 86_400)).contains("86400"))
        XCTAssertTrue(ru.cliArgumentError(.exceedsMaximum(option: "--seconds", maximum: 86_400)).contains("86400"))
        XCTAssertTrue(en.issueDetail(CommandIssue.recoveryStateSaveFailed).contains("recovery state"))
        XCTAssertTrue(ru.issueDetail(CommandIssue.displayObservationFailed("-1")).contains("-1"))
        XCTAssertTrue(ru.displayObservationError("-1").contains("-1"))
        XCTAssertTrue(en.issueDetail(CommandIssue.displayAmbiguous(3)).contains("3"))
        XCTAssertTrue(ru.issueDetail(CommandIssue.displayChanged).contains("изменилась"))
        XCTAssertTrue(en.issueDetail(CommandIssue.cancelledBySettings).contains("rule"))
    }
}
