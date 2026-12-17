import BlackoutCore
import Foundation

final class IdleRulesTests: TestCase {
    @objc func testDefaultsMatchProposedInitialValues() {
        let s = Settings()
        XCTAssertFalse(s.idleEnabled)
        XCTAssertFalse(s.nightIdleEnabled)
        XCTAssertFalse(s.scheduleEnabled)
        XCTAssertEqual(s.idleTimeoutMinutes, 15)
        XCTAssertEqual(s.nightStartMinute, 0)
        XCTAssertEqual(s.nightEndMinute, 8 * 60)
        XCTAssertEqual(s.nightTimeoutMinutes, 2)
        XCTAssertEqual(s.autoWakeMode, .off)
        XCTAssertTrue(s.videoExceptionEnabled)
        XCTAssertTrue(s.callExceptionEnabled)
        XCTAssertTrue(s.screenShareExceptionEnabled)
        XCTAssertTrue(s.selectedAppsExceptionEnabled)
        XCTAssertTrue(s.selectedApps.isEmpty)
        XCTAssertTrue(s.scheduleWeekdays.contains(1))
        XCTAssertTrue(s.scheduleWeekdays.contains(7))
    }

    @objc func testDayIdleFiresOncePerCycleAndResetsOnInput() {
        var settings = baseSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 15

        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)

        XCTAssertTrue(h.run(seconds: 899).isEmpty)
        let first = h.tick(by: 1)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first.first?.action, .off)
        XCTAssertEqual(first.first?.reason, .idle)
        XCTAssertEqual(first.first?.target?.id, Fixtures.monitor.id)
        XCTAssertEqual(h.now, start.addingTimeInterval(900))
        h.apply(first[0])

        // While idle remains large, the completed cycle must not fire again.
        XCTAssertTrue(h.engine.idleCycleCompleted)
        XCTAssertTrue(h.run(seconds: 1_800).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .softwareOff)

        // Physical power-on plus new input starts a new cycle.
        h.externalPowerOn()
        h.lastInputAt = h.now
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertFalse(h.engine.idleCycleCompleted)

        // Input in the middle resets the timeout.
        XCTAssertTrue(h.run(seconds: 599).isEmpty)  // now 600s after input
        h.lastInputAt = h.now
        XCTAssertTrue(h.run(seconds: 899).isEmpty)
        let second = h.tick(by: 1)
        XCTAssertEqual(second.count, 1)
        XCTAssertEqual(second.first?.reason, .idle)
        XCTAssertEqual(second.first?.target?.id, Fixtures.monitor.id)
        h.apply(second[0])

        XCTAssertTrue(h.run(seconds: 600).isEmpty)
        let records = h.engine.persisted.lastCommand
        XCTAssertEqual(records?.action, .off)
        XCTAssertEqual(records?.outcome, .confirmed)
    }

    @objc func testInputBeforeThresholdOnlyResetsTimer() {
        var settings = baseSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 10
        let start = makeDate(2026, 12, 16, 9, 0, 0)
        let h = Harness(settings: settings, start: start)

        XCTAssertTrue(h.run(seconds: 500).isEmpty)
        h.lastInputAt = h.now
        XCTAssertTrue(h.run(seconds: 599).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.count, 1)
        XCTAssertEqual(command.first?.reason, .idle)
        XCTAssertEqual(h.now, start.addingTimeInterval(500 + 600))
    }

    @objc func testNightIntervalHelperCrossesMidnight() {
        XCTAssertTrue(Schedule.isMinute(0, inIntervalFrom: 0, to: 480))
        XCTAssertTrue(Schedule.isMinute(479, inIntervalFrom: 0, to: 480))
        XCTAssertFalse(Schedule.isMinute(480, inIntervalFrom: 0, to: 480))
        XCTAssertFalse(Schedule.isMinute(23 * 60 + 59, inIntervalFrom: 0, to: 480))

        XCTAssertTrue(Schedule.isMinute(22 * 60, inIntervalFrom: 22 * 60, to: 6 * 60))
        XCTAssertTrue(Schedule.isMinute(23 * 60 + 59, inIntervalFrom: 22 * 60, to: 6 * 60))
        XCTAssertTrue(Schedule.isMinute(0, inIntervalFrom: 22 * 60, to: 6 * 60))
        XCTAssertTrue(Schedule.isMinute(5 * 60 + 59, inIntervalFrom: 22 * 60, to: 6 * 60))
        XCTAssertFalse(Schedule.isMinute(6 * 60, inIntervalFrom: 22 * 60, to: 6 * 60))
        XCTAssertFalse(Schedule.isMinute(21 * 60 + 59, inIntervalFrom: 22 * 60, to: 6 * 60))

        // Equal start and end is an empty interval, not 24 hours.
        XCTAssertFalse(Schedule.isMinute(12 * 60, inIntervalFrom: 60, to: 60))
    }

    @objc func testNightTimeoutReplacesDayTimeoutAcrossMidnight() {
        var settings = baseSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 10
        settings.nightIdleEnabled = true
        settings.nightStartMinute = 0
        settings.nightEndMinute = 8 * 60
        settings.nightTimeoutMinutes = 2

        let start = makeDate(2026, 12, 16, 23, 57, 0)
        let h = Harness(settings: settings, start: start)

        XCTAssertTrue(h.run(seconds: 179).isEmpty)  // 23:59:59, still day rule
        let commands = h.tick(by: 1)  // 00:00:00, night rule takes over
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(commands.first?.reason, .nightIdle)
        XCTAssertEqual(h.engine.applicableIdleRule, .night)
        XCTAssertEqual(h.engine.applicableTimeout, 120)
        XCTAssertTrue(h.engine.inNightWindow)
    }

    @objc func testMorningEndReturnsDayTimeoutWithoutForcedPowerOn() {
        var settings = baseSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 10
        settings.nightIdleEnabled = true
        settings.nightStartMinute = 0
        settings.nightEndMinute = 8 * 60
        settings.nightTimeoutMinutes = 2

        let start = makeDate(2026, 12, 17, 7, 58, 0)
        let h = Harness(settings: settings, start: start)

        XCTAssertTrue(h.run(seconds: 119).isEmpty)  // 07:59:59, idle 119s is below the 2m night timeout
        let atMorning = h.tick(by: 1)  // 08:00:00, night window ends
        XCTAssertTrue(atMorning.isEmpty)
        XCTAssertEqual(h.engine.applicableIdleRule, .day)
        XCTAssertEqual(h.engine.applicableTimeout, 600)
        XCTAssertFalse(h.engine.inNightWindow)

        XCTAssertTrue(h.run(seconds: 479).isEmpty)  // 08:07:59, 599s idle
        let commands = h.tick(by: 1)  // 08:08:00, 600s idle
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(commands.first?.reason, .idle)
        XCTAssertEqual(h.now, start.addingTimeInterval(600))
    }

    @objc func testNightRuleIsIndependentOfDayRule() {
        var settings = baseSettings()
        settings.idleEnabled = false
        settings.nightIdleEnabled = true
        settings.nightStartMinute = 22 * 60
        settings.nightEndMinute = 6 * 60
        settings.nightTimeoutMinutes = 2

        // Outside the window the night-only rule never fires.
        let dayH = Harness(settings: settings, start: makeDate(2026, 12, 16, 12, 0, 0))
        XCTAssertTrue(dayH.run(seconds: 1_800).isEmpty)

        // Crossing midnight inside 22:00-06:00 uses the night timeout.
        let nightH = Harness(settings: settings, start: makeDate(2026, 12, 16, 23, 59, 0))
        XCTAssertTrue(nightH.run(seconds: 119).isEmpty)
        let commands = nightH.tick(by: 1)
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(commands.first?.reason, .nightIdle)

        // 05:59:59 is still night, 06:00:00 ends the window and there is no day rule to take over.
        let morningH = Harness(settings: settings, start: makeDate(2026, 12, 17, 5, 58, 0))
        XCTAssertTrue(morningH.run(seconds: 119).isEmpty)
        let atSix = morningH.tick(by: 1)
        XCTAssertTrue(atSix.isEmpty)
        XCTAssertNil(morningH.engine.applicableIdleRule)
        XCTAssertNil(morningH.engine.applicableTimeout)
    }

    @objc func testNightTimeoutOverridesDayEvenIfDayWouldFireEarlier() {
        var settings = baseSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 1  // would fire quickly if day rule were used
        settings.nightIdleEnabled = true
        settings.nightStartMinute = 0
        settings.nightEndMinute = 8 * 60
        settings.nightTimeoutMinutes = 5

        let start = makeDate(2026, 12, 17, 1, 0, 0)
        let h = Harness(settings: settings, start: start)
        XCTAssertTrue(h.run(seconds: 299).isEmpty)
        let commands = h.tick(by: 1)
        XCTAssertEqual(commands.first?.reason, .nightIdle)
        XCTAssertEqual(h.engine.applicableTimeout, 300)
    }

    @objc func testMultipleExternalDisplaysRefuseToGuess() {
        var settings = baseSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 1

        let second = DisplayDescriptor(id: 4, uuid: "OTHER", vendorID: 1, modelID: 2, name: "Second")
        let snapshot = DisplaySnapshot(active: [Fixtures.monitor, second], online: [Fixtures.monitor, second])
        let h = Harness(settings: settings, start: makeDate(2026, 12, 16, 10, 0, 0), snapshot: snapshot)

        XCTAssertTrue(h.run(seconds: 300).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .ambiguous(count: 2))
        XCTAssertEqual(h.engine.manualOff(now: h.now, snapshot: snapshot), .ambiguous(count: 2))
        XCTAssertEqual(h.engine.manualOn(now: h.now, snapshot: snapshot), .ambiguous(count: 2))
    }

    @objc func testVirtualFallbackAndBuiltinAreNotTargets() {
        let builtinOnly = DisplaySnapshot(
            active: [Fixtures.builtin, Fixtures.dummy], online: [Fixtures.builtin, Fixtures.dummy])
        XCTAssertEqual(resolveExternalTarget(in: builtinOnly), .noExternal)

        let builtinPlusExternal = DisplaySnapshot(
            active: [Fixtures.builtin, Fixtures.monitor], online: [Fixtures.builtin, Fixtures.monitor])
        XCTAssertEqual(resolveExternalTarget(in: builtinPlusExternal), .unique(Fixtures.monitor))
    }
}
