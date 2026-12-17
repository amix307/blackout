import BlackoutCore
import Foundation

final class ScheduleTests: TestCase {
    private func scheduleSettings() -> Settings {
        var s = baseSettings()
        s.scheduleEnabled = true
        s.scheduleMinuteOfDay = 3 * 60
        s.scheduleWeekdays = Set(1...7)
        return s
    }

    @objc func testStrictScheduleFiresOnceAndWorkContinuesAfterManualOn() {
        let start = makeDate(2026, 12, 16, 2, 59, 50)
        let h = Harness(settings: scheduleSettings(), start: start)

        XCTAssertTrue(h.run(seconds: 9).isEmpty)  // 02:59:59
        let first = h.tick(by: 1)  // 03:00:00
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first.first?.action, .off)
        XCTAssertEqual(first.first?.reason, .strictSchedule)
        XCTAssertEqual(first.first?.target?.id, Fixtures.monitor.id)
        h.apply(first[0])
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-12-16T03:00")
        XCTAssertEqual(h.engine.monitorState, .softwareOff)

        // No repeat while the monitor stays off.
        XCTAssertTrue(h.run(seconds: 60).isEmpty)

        // Manual power-on via the app; work continues, no immediate re-disconnect.
        let on = h.engine.manualOn(now: h.now, snapshot: h.snapshot)
        guard case .command(let onCommand) = on else { return XCTFail("expected manual on command") }
        XCTAssertEqual(onCommand.action, .on)
        XCTAssertEqual(onCommand.targetToEnable?.id, Fixtures.monitor.id)
        h.apply(onCommand)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))
        XCTAssertNil(h.engine.persisted.softwareDisabledTarget)
        XCTAssertTrue(h.run(seconds: 60).isEmpty)  // no immediate idle/schedule re-fire

        // Next calendar day at 03:00 fires exactly once again.
        let nextOccurrence = makeDate(2026, 12, 17, 3, 0, 0)
        XCTAssertTrue(h.run(until: nextOccurrence.addingTimeInterval(-5), step: 5).isEmpty)
        XCTAssertTrue(h.run(seconds: 4).isEmpty)
        let second = h.tick(by: 1)
        XCTAssertEqual(second.count, 1)
        XCTAssertEqual(second.first?.reason, .strictSchedule)
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-12-17T03:00")
    }

    @objc func testScheduleFiresIndependentlyOfIdleExceptions() {
        let start = makeDate(2026, 12, 16, 2, 59, 55)
        let h = Harness(settings: scheduleSettings(), start: start)
        h.rawExceptions = [
            .video(appName: "TestApp", assertion: "Тестовое видео"),
            .selectedApp(name: "Тест", bundleID: "com.example.test", mode: .active),
        ]
        // Configure the selected-app rule so the exception is not filtered out.
        var settings = scheduleSettings()
        settings.selectedApps = [SelectedAppRule(bundleIdentifier: "com.example.test", name: "Тест", mode: .active)]
        h.engine.updateSettings(settings, now: h.now)

        XCTAssertTrue(h.run(seconds: 4).isEmpty)
        let commands = h.tick(by: 1)
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(commands.first?.reason, .strictSchedule)
        XCTAssertEqual(h.engine.activeExceptions.count, 2)
    }

    @objc func testElapsedScheduleDoesNotRepeatAfterRestart() {
        let start = makeDate(2026, 12, 16, 2, 59, 58)
        let first = Harness(settings: scheduleSettings(), start: start)
        XCTAssertTrue(first.run(seconds: 1).isEmpty)
        let commands = first.tick(by: 1)  // 03:00:00
        XCTAssertEqual(commands.count, 1)
        first.apply(commands[0])
        let persisted = first.engine.persisted

        // Simulate app restart after the user already powered the monitor back on.
        for restartAt in [
            makeDate(2026, 12, 16, 3, 0, 5),
            makeDate(2026, 12, 16, 3, 10, 0),
            makeDate(2026, 12, 16, 7, 0, 0),
        ] {
            let restarted = Harness(
                settings: scheduleSettings(),
                start: restartAt,
                snapshot: Fixtures.active,
                persisted: persisted
            )
            XCTAssertTrue(restarted.run(seconds: 120).isEmpty, "restart at \(restartAt) must not replay 03:00")
            XCTAssertEqual(restarted.engine.monitorState, .active(Fixtures.monitor))
        }
    }

    @objc func testMissedScheduleIsNotBackfilledAtLaunchOrWake() {
        // Launch after 03:00.
        let launch = Harness(
            settings: scheduleSettings(),
            start: makeDate(2026, 12, 16, 3, 10, 0)
        )
        XCTAssertTrue(launch.run(seconds: 120).isEmpty)
        XCTAssertNil(launch.engine.persisted.lastHandledScheduleKey)
        XCTAssertEqual(
            launch.engine.nextScheduleOccurrence(after: launch.now),
            makeDate(2026, 12, 17, 3, 0, 0)
        )

        // Engine was running before 03:00, then Mac woke at 03:10.
        let wake = Harness(settings: scheduleSettings(), start: makeDate(2026, 12, 16, 2, 59, 50))
        XCTAssertTrue(wake.run(seconds: 5).isEmpty)  // 02:59:55
        let wakeTime = makeDate(2026, 12, 16, 3, 10, 0)
        wake.now = wakeTime
        wake.engine.handleWake(at: wakeTime)
        XCTAssertTrue(wake.tick(by: 1).isEmpty)
        XCTAssertTrue(wake.run(seconds: 120).isEmpty)
        XCTAssertNil(wake.engine.persisted.lastHandledScheduleKey)
        XCTAssertEqual(
            wake.engine.nextScheduleOccurrence(after: wake.now),
            makeDate(2026, 12, 17, 3, 0, 0)
        )
    }

    @objc func testClockJumpAcrossScheduleIsTreatedAsMissed() {
        let h = Harness(settings: scheduleSettings(), start: makeDate(2026, 12, 16, 2, 59, 50))
        XCTAssertTrue(h.run(seconds: 5).isEmpty)  // 02:59:55
        // A six-second evaluation gap exceeding the configured 5s threshold skips the 03:00 event.
        XCTAssertTrue(h.tick(by: 6).isEmpty)  // 03:00:01
        XCTAssertTrue(h.run(seconds: 120).isEmpty)
        XCTAssertNil(h.engine.persisted.lastHandledScheduleKey)
    }

    @objc func testClockMovedBackDoesNotReplayHandledOccurrence() {
        let h = Harness(settings: scheduleSettings(), start: makeDate(2026, 12, 16, 2, 59, 58))
        XCTAssertTrue(h.run(seconds: 1).isEmpty)
        let fire = h.tick(by: 1)  // 03:00:00
        XCTAssertEqual(fire.count, 1)
        h.apply(fire[0])

        // Manual on, then the wall clock moves backwards to 02:59 and crosses 03:00 again.
        let on = h.engine.manualOn(now: h.now, snapshot: h.snapshot)
        guard case .command(let onCommand) = on else { return XCTFail("expected manual on") }
        h.apply(onCommand)
        XCTAssertTrue(h.tick(by: -120).isEmpty)  // back to 02:59:01, discontinuity
        XCTAssertTrue(h.run(seconds: 180).isEmpty)  // crosses 03:00:00 again
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-12-16T03:00")
    }

    @objc func testTimezoneChangeDoesNotRepeatSameLocalOccurrence() {
        let h = Harness(
            settings: scheduleSettings(), start: makeDate(2026, 12, 16, 2, 59, 55, timeZoneID: "Europe/Moscow"))
        XCTAssertTrue(h.run(seconds: 4).isEmpty)
        let fire = h.tick(by: 1)  // 03:00 Moscow = 00:00 UTC
        XCTAssertEqual(fire.count, 1)
        h.apply(fire[0])
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-12-16T03:00")

        // Same instant is 01:00 in Berlin. The monitor is turned on by the user.
        h.calendarBox.calendar = makeCalendar("Europe/Berlin")
        let on = h.engine.manualOn(now: h.now, snapshot: h.snapshot)
        guard case .command(let onCommand) = on else { return XCTFail("expected manual on") }
        h.apply(onCommand)

        // 03:00 Berlin on the same local date must not fire the already handled event again.
        let berlin0300 = makeDate(2026, 12, 16, 3, 0, 0, timeZoneID: "Europe/Berlin")
        XCTAssertTrue(h.run(until: berlin0300.addingTimeInterval(-1), step: 5).isEmpty)
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertTrue(h.run(seconds: 120).isEmpty)
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-12-16T03:00")

        // The next local date is a new schedule occurrence and still works in the new timezone.
        let berlinNextDay = makeDate(2026, 12, 17, 3, 0, 0, timeZoneID: "Europe/Berlin")
        XCTAssertTrue(h.run(until: berlinNextDay.addingTimeInterval(-1), step: 5).isEmpty)
        let nextDay = h.tick(by: 1)
        XCTAssertEqual(nextDay.count, 1)
        XCTAssertEqual(nextDay.first?.reason, .strictSchedule)
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-12-17T03:00")
    }

    @objc func testDSTSpringForwardSkipsNonexistentTimeAndFiresNextDay() {
        let ny = makeCalendar("America/New_York")
        let mar8Noon = makeDate(2026, 3, 8, 12, 0, 0, timeZoneID: "America/New_York")
        XCTAssertNil(Schedule.occurrence(onLocalDayOf: mar8Noon, minuteOfDay: 2 * 60 + 30, calendar: ny))
        XCTAssertEqual(
            Schedule.nextOccurrence(
                after: makeDate(2026, 3, 8, 1, 0, 0, timeZoneID: "America/New_York"),
                minuteOfDay: 2 * 60 + 30,
                weekdays: Set(1...7),
                calendar: ny
            ),
            makeDate(2026, 3, 9, 2, 30, 0, timeZoneID: "America/New_York")
        )

        var settings = scheduleSettings()
        settings.scheduleMinuteOfDay = 2 * 60 + 30
        let start = makeDate(2026, 3, 8, 1, 59, 0, timeZoneID: "America/New_York")
        let h = Harness(settings: settings, start: start, calendar: ny)

        XCTAssertTrue(h.run(seconds: 60).isEmpty)  // 02:00 does not exist, local time becomes 03:00
        XCTAssertTrue(h.run(until: makeDate(2026, 3, 8, 12, 0, 0, timeZoneID: "America/New_York"), step: 5).isEmpty)
        XCTAssertNil(h.engine.persisted.lastHandledScheduleKey)

        let nextDay = makeDate(2026, 3, 9, 2, 30, 0, timeZoneID: "America/New_York")
        XCTAssertTrue(h.run(until: nextDay.addingTimeInterval(-10), step: 5).isEmpty)
        XCTAssertTrue(h.run(seconds: 9).isEmpty)
        let commands = h.tick(by: 1)
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(commands.first?.reason, .strictSchedule)
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-03-09T02:30")
    }

    @objc func testDSTFallBackFiresRepeatedLocalTimeOnlyOnce() {
        // America/New_York falls back on 2026-11-01: 01:30 occurs at 05:30 UTC (EDT)
        // and again at 06:30 UTC (EST).
        let ny = makeCalendar("America/New_York")
        var settings = scheduleSettings()
        settings.scheduleMinuteOfDay = 60 + 30
        let start = makeDate(2026, 11, 1, 4, 30, 0, timeZoneID: "UTC")  // 00:30 EDT
        let h = Harness(settings: settings, start: start, calendar: ny)

        let first130 = makeDate(2026, 11, 1, 5, 30, 0, timeZoneID: "UTC")
        XCTAssertTrue(h.run(until: first130.addingTimeInterval(-1), step: 1).isEmpty)
        let first = h.tick(by: 1)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first.first?.reason, .strictSchedule)
        h.apply(first[0])
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-11-01T01:30")

        // Turn the monitor on again before the repeated 01:30 EST.
        let on = h.engine.manualOn(now: h.now, snapshot: h.snapshot)
        guard case .command(let onCommand) = on else { return XCTFail("expected manual on") }
        h.apply(onCommand)

        let second130 = makeDate(2026, 11, 1, 6, 30, 0, timeZoneID: "UTC")
        XCTAssertTrue(h.run(until: second130.addingTimeInterval(-1), step: 5).isEmpty)
        XCTAssertTrue(h.tick(by: 1).isEmpty)  // repeated 01:30 must not fire again
        XCTAssertTrue(h.run(seconds: 60).isEmpty)
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-11-01T01:30")
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))

        // Next day's 01:30 EST is a new occurrence.
        let nextDay130 = makeDate(2026, 11, 2, 6, 30, 0, timeZoneID: "UTC")
        XCTAssertTrue(h.run(until: nextDay130.addingTimeInterval(-1), step: 5).isEmpty)
        let nextDay = h.tick(by: 1)
        XCTAssertEqual(nextDay.count, 1)
        XCTAssertEqual(nextDay.first?.reason, .strictSchedule)
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-11-02T01:30")
    }

    @objc func testWeekdaySelectionAndNextOccurrence() {
        // 2026-12-18 is Friday. After Friday 23:30 the next weekday-only occurrence is Monday 23:00.
        let calendar = makeCalendar()
        let fridayLate = makeDate(2026, 12, 18, 23, 30, 0)
        let next = Schedule.nextOccurrence(
            after: fridayLate,
            minuteOfDay: 23 * 60,
            weekdays: [1, 2, 3, 4, 5],
            calendar: calendar
        )
        XCTAssertEqual(next, makeDate(2026, 12, 21, 23, 0, 0))
        XCTAssertEqual(Schedule.isoWeekday(for: makeDate(2026, 12, 21, 23, 0, 0), calendar: calendar), 1)
        XCTAssertEqual(Schedule.isoWeekday(for: makeDate(2026, 12, 20, 23, 0, 0), calendar: calendar), 7)
    }

    @objc func testNextOccurrenceSkipsWeeklyDSTGap() {
        // 2026-03-08 is Sunday and 02:30 does not exist in America/New_York; the next valid
        // Sunday occurrence is a week later and must still be found by nextOccurrence.
        let ny = makeCalendar("America/New_York")
        let reference = makeDate(2026, 3, 1, 3, 0, 0, timeZoneID: "America/New_York")
        let next = Schedule.nextOccurrence(
            after: reference, minuteOfDay: 2 * 60 + 30, weekdays: [7], calendar: ny)
        XCTAssertEqual(next, makeDate(2026, 3, 15, 2, 30, 0, timeZoneID: "America/New_York"))
    }

    @objc func testScheduleOnSaturdayDoesNotFireOnDisabledWeekday() {
        var settings = scheduleSettings()
        settings.scheduleWeekdays = [1, 2, 3, 4, 5]  // Mon-Fri
        // 2026-12-19 is Saturday.
        let h = Harness(settings: settings, start: makeDate(2026, 12, 19, 2, 59, 50))
        XCTAssertTrue(h.run(seconds: 120).isEmpty)
        XCTAssertNil(h.engine.persisted.lastHandledScheduleKey)
        XCTAssertEqual(h.engine.nextScheduleOccurrence(after: h.now), makeDate(2026, 12, 21, 3, 0, 0))
    }

    @objc func testScheduleAndIdleAtSameMomentProduceOneCommand() {
        var settings = scheduleSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 15
        let start = makeDate(2026, 12, 16, 2, 45, 0)
        let h = Harness(settings: settings, start: start)
        h.lastInputAt = start

        let before = h.run(until: makeDate(2026, 12, 16, 3, 0, 0).addingTimeInterval(-1), step: 1)
        XCTAssertTrue(before.isEmpty)
        let atThree = h.tick(by: 1)
        XCTAssertEqual(atThree.count, 1)
        XCTAssertEqual(atThree.first?.reason, .strictSchedule)
        h.apply(atThree[0])
        XCTAssertTrue(h.run(seconds: 600).isEmpty)
        XCTAssertTrue(h.engine.idleCycleCompleted)
    }
}
