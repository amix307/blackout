import BlackoutCore
import Foundation

final class AutoWakeAndDisplayTests: TestCase {
    private func idleSettings(minutes: Int = 1) -> Settings {
        var s = baseSettings()
        s.idleEnabled = true
        s.idleTimeoutMinutes = minutes
        return s
    }

    @objc func testAutomaticDisconnectWakesFromKeyboardAndMouse() {
        var settings = idleSettings()
        settings.autoWakeMode = .keyboardAndMouse
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        h.lastKeyAt = start
        h.lastMouseAt = start

        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let off = h.tick(by: 1)
        XCTAssertEqual(off.count, 1)
        XCTAssertEqual(off.first?.reason, .idle)
        h.apply(off[0])
        XCTAssertTrue(h.engine.autoWakeEligible)
        XCTAssertEqual(h.engine.autoWakeArmedAt, h.now)
        XCTAssertEqual(h.engine.monitorState, .softwareOff)

        // Old activity before the disconnect must not wake the monitor.
        XCTAssertTrue(h.tick(by: 1).isEmpty)

        // Mouse activity after arming does.
        h.lastMouseAt = h.now
        let wake = h.tick(by: 1)
        XCTAssertEqual(wake.count, 1)
        XCTAssertEqual(wake.first?.action, .on)
        XCTAssertEqual(wake.first?.reason, .autoWakeMouse)
        XCTAssertEqual(wake.first?.targetToEnable?.id, Fixtures.monitor.id)
        h.apply(wake[0])
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))
        XCTAssertFalse(h.engine.autoWakeEligible)
        XCTAssertNil(h.engine.autoWakeArmedAt)

        // The wake started a new idle cycle; one timeout later the monitor disconnects again.
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let secondOff = h.tick(by: 1)
        XCTAssertEqual(secondOff.count, 1)
        XCTAssertEqual(secondOff.first?.reason, .idle)
    }

    @objc func testKeyboardOnlyModeIgnoresMouseAndWakesOnKey() {
        var settings = idleSettings()
        settings.autoWakeMode = .keyboard
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        h.lastKeyAt = start
        h.lastMouseAt = start
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let off = h.tick(by: 1)
        XCTAssertEqual(off.first?.reason, .idle)
        h.apply(off[0])

        // Mouse movement after arming is ignored in keyboard-only mode.
        XCTAssertTrue(h.tick(by: 1).isEmpty)  // now 10:01:01
        h.lastMouseAt = h.now
        XCTAssertTrue(h.tick(by: 1).isEmpty)  // mouse timestamp > armedAt, but mode is keyboard
        h.lastMouseAt = h.now
        XCTAssertTrue(h.tick(by: 1).isEmpty)

        h.lastKeyAt = h.now
        let wake = h.tick(by: 1)
        XCTAssertEqual(wake.count, 1)
        XCTAssertEqual(wake.first?.reason, .autoWakeKeyboard)
    }

    @objc func testManualDisconnectIsNotCancelledByInput() {
        var settings = idleSettings()
        settings.autoWakeMode = .keyboardAndMouse
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        h.lastKeyAt = start
        h.lastMouseAt = start

        let manual = h.performManualOff()
        XCTAssertEqual(manual?.reason, .manual)
        XCTAssertFalse(h.engine.autoWakeEligible)
        XCTAssertNil(h.engine.autoWakeArmedAt)

        h.lastKeyAt = h.now.addingTimeInterval(1)
        h.lastMouseAt = h.now.addingTimeInterval(1)
        XCTAssertTrue(h.run(seconds: 30).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .softwareOff)
        XCTAssertEqual(h.engine.persisted.lastCommand?.action, .off)
        XCTAssertEqual(h.engine.persisted.lastCommand?.reason, .manual)
    }

    @objc func testAutoWakeOffNeverWakes() {
        var settings = idleSettings()
        settings.autoWakeMode = .off
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        h.lastKeyAt = start
        h.lastMouseAt = start
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let off = h.tick(by: 1)
        h.apply(off[0])

        for _ in 0..<10 {
            let _ = h.tick(by: 1)
            h.lastKeyAt = h.now
            h.lastMouseAt = h.now
            XCTAssertTrue(h.tick(by: 1).isEmpty)
        }
        XCTAssertEqual(h.engine.monitorState, .softwareOff)
        XCTAssertEqual(h.engine.persisted.lastCommand?.action, .off)
    }

    @objc func testDisconnectCommandEventsDoNotWakeImmediately() {
        var settings = idleSettings()
        settings.autoWakeMode = .keyboardAndMouse
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        h.lastKeyAt = start
        h.lastMouseAt = start
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let off = h.tick(by: 1)  // issued at 10:01:00
        XCTAssertEqual(off.first?.reason, .idle)

        // The command finishes at 10:01:00.5; an event at 10:01:00.2 belongs to the disconnect gesture.
        let finished = h.now.addingTimeInterval(0.5)
        h.apply(off[0], finishedAt: finished)
        h.lastKeyAt = h.now.addingTimeInterval(0.2)  // 10:01:00.2 <= armedAt
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .softwareOff)

        // Only an event strictly after arming wakes the monitor.
        h.lastKeyAt = h.now  // 10:01:01 > 10:01:00.5
        let wake = h.tick(by: 1)
        XCTAssertEqual(wake.count, 1)
        XCTAssertEqual(wake.first?.reason, .autoWakeKeyboard)
    }

    @objc func testFailedAutoWakeIsConsumedAndManualReconnectStillWorks() {
        var settings = idleSettings()
        settings.autoWakeMode = .keyboardAndMouse
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        h.lastKeyAt = start
        h.lastMouseAt = start
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let off = h.tick(by: 1)
        h.apply(off[0])

        XCTAssertTrue(h.tick(by: 1).isEmpty)
        h.lastKeyAt = h.now
        let wake = h.tick(by: 1)
        XCTAssertEqual(wake.first?.reason, .autoWakeKeyboard)
        h.apply(wake[0], outcome: .failed("симуляция ошибки включения"))
        XCTAssertEqual(h.engine.monitorState, .softwareOff)
        XCTAssertTrue(h.engine.autoWakeEligible)
        XCTAssertTrue(h.engine.autoWakeConsumed)
        XCTAssertNotNil(h.engine.persisted.softwareDisabledTarget)
        XCTAssertEqual(h.engine.persisted.lastCommand?.outcome, .failed("симуляция ошибки включения"))

        // No retry storm from subsequent input in the same off cycle.
        for _ in 0..<5 {
            let _ = h.tick(by: 1)
            h.lastKeyAt = h.now
            h.lastMouseAt = h.now
            XCTAssertTrue(h.tick(by: 1).isEmpty)
        }

        // The explicit command remains available.
        let manualOn = h.performManualOn()
        XCTAssertEqual(manualOn?.action, .on)
        XCTAssertEqual(manualOn?.reason, .manual)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))
    }

    @objc func testPauseBlocksAutoWakeAndRearmsOnlyForInputAfterResume() {
        var settings = idleSettings()
        settings.autoWakeMode = .keyboard
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        h.lastKeyAt = start
        h.lastMouseAt = start
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let off = h.tick(by: 1)
        h.apply(off[0])

        h.engine.pause(for: nil, now: h.now)
        XCTAssertTrue(h.tick(by: 1).isEmpty)  // now 10:01:01, pause starts
        h.lastKeyAt = h.now  // key pressed during pause
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .softwareOff)

        let resumeTime = h.now.addingTimeInterval(1)
        h.engine.resume(now: resumeTime)
        h.now = resumeTime
        XCTAssertTrue(h.tick(by: 1).isEmpty)  // key during pause is older than re-armed time
        XCTAssertEqual(h.engine.monitorState, .softwareOff)

        h.lastKeyAt = h.now
        let wake = h.tick(by: 1)
        XCTAssertEqual(wake.count, 1)
        XCTAssertEqual(wake.first?.reason, .autoWakeKeyboard)
    }

    @objc func testPhysicalPowerOnIsDetectedAndStartsFreshIdleCycle() {
        var settings = idleSettings()
        settings.autoWakeMode = .keyboardAndMouse
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        h.lastKeyAt = start
        h.lastMouseAt = start

        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let off = h.tick(by: 1)
        h.apply(off[0])
        XCTAssertTrue(h.run(seconds: 60).isEmpty)  // now 10:02:00, still physically off

        // User presses the monitor's power button. No new keyboard/mouse input arrives.
        h.externalPowerOn()
        let appeared = h.tick(by: 1)  // 10:02:01
        XCTAssertTrue(appeared.isEmpty)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))
        XCTAssertNil(h.engine.persisted.softwareDisabledTarget)
        XCTAssertFalse(h.engine.autoWakeEligible)
        XCTAssertEqual(h.engine.effectiveIdle, 0, accuracy: 0.001)

        // Raw idle is over two minutes, yet the old idle value must not trigger an immediate off.
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let secondOff = h.tick(by: 1)  // 60s after appearance
        XCTAssertEqual(secondOff.count, 1)
        XCTAssertEqual(secondOff.first?.reason, .idle)
    }

    @objc func testNoCommandToStaleDisplayAndRediscoveryWithNewTransientID() {
        let settings = idleSettings(minutes: 1)
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)

        XCTAssertTrue(h.run(seconds: 30).isEmpty)
        // Cable unplugged before the timeout: no usable external monitor in the active list.
        h.snapshot = Fixtures.empty
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .unknown)
        XCTAssertTrue(h.run(seconds: 120).isEmpty)  // idle is far above timeout, but there is no target

        // Cable plugged back: macOS assigned a new transient ID (9), same monitor identity.
        h.snapshot = Fixtures.activeNewID
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitorNewID))
        XCTAssertEqual(h.engine.effectiveIdle, 0, accuracy: 0.001)

        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.count, 1)
        XCTAssertEqual(command.first?.target?.id, Fixtures.monitorNewID.id)
        XCTAssertEqual(command.first?.target?.uuid, Fixtures.monitor.uuid)
        h.apply(command[0])
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget?.id, Fixtures.monitorNewID.id)
    }

    @objc func testCableReplugAfterSoftwareOffClearsOldDisabledTarget() {
        let settings = idleSettings(minutes: 1)
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)

        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let off = h.tick(by: 1)
        h.apply(off[0])
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget?.id, Fixtures.monitor.id)
        XCTAssertTrue(h.run(seconds: 30).isEmpty)

        // The monitor is unplugged and plugged back: it appears with a new ID and is active again.
        h.snapshot = Fixtures.activeNewID
        XCTAssertTrue(h.tick(by: 1).isEmpty)  // must not send enable to old ID 3
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitorNewID))
        XCTAssertNil(h.engine.persisted.softwareDisabledTarget)
        XCTAssertEqual(h.engine.manualOn(now: h.now, snapshot: h.snapshot), .alreadyActive)

        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let newOff = h.tick(by: 1)
        XCTAssertEqual(newOff.count, 1)
        XCTAssertEqual(newOff.first?.target?.id, Fixtures.monitorNewID.id)
    }

    @objc func testEnableUsesStoredTargetOnlyWhileMonitorIsAbsent() {
        let settings = idleSettings(minutes: 1)
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let off = h.tick(by: 1)
        h.apply(off[0])

        let on = h.engine.manualOn(now: h.now, snapshot: h.snapshot)
        guard case .command(let command) = on else { return XCTFail("expected enable command") }
        XCTAssertEqual(command.action, .on)
        XCTAssertEqual(command.targetToEnable?.id, Fixtures.monitor.id)
        XCTAssertNil(command.target)

        // If the monitor already came back on its own, no enable command is emitted.
        h.snapshot = Fixtures.activeNewID
        XCTAssertEqual(h.engine.manualOn(now: h.now, snapshot: h.snapshot), .alreadyActive)
    }

    @objc func testPersistedSoftwareOffAllowsEnableAfterRestart() {
        var persisted = PersistedEngineState()
        persisted.softwareDisabledTarget = Fixtures.monitor
        let h = Harness(
            settings: idleSettings(),
            start: makeDate(2026, 12, 16, 10, 0, 0),
            snapshot: Fixtures.off,
            persisted: persisted
        )
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .softwareOff)
        XCTAssertTrue(h.run(seconds: 120).isEmpty)

        let on = h.engine.manualOn(now: h.now, snapshot: h.snapshot)
        guard case .command(let command) = on else { return XCTFail("expected enable command") }
        XCTAssertEqual(command.action, .on)
        XCTAssertEqual(command.targetToEnable?.id, Fixtures.monitor.id)
    }

    @objc func testAutoWakeAlsoWorksAfterStrictScheduleDisconnect() {
        var settings = baseSettings()
        settings.scheduleEnabled = true
        settings.scheduleMinuteOfDay = 3 * 60
        settings.autoWakeMode = .keyboard
        let h = Harness(settings: settings, start: makeDate(2026, 12, 16, 2, 59, 58))
        h.lastKeyAt = h.now
        h.lastMouseAt = h.now

        XCTAssertTrue(h.run(seconds: 1).isEmpty)
        let off = h.tick(by: 1)
        XCTAssertEqual(off.first?.reason, .strictSchedule)
        h.apply(off[0])
        XCTAssertTrue(h.engine.autoWakeEligible)

        let pausedInput = h.now
        h.lastKeyAt = pausedInput  // timestamp equal to command time, not after arming
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        h.lastKeyAt = h.now
        let wake = h.tick(by: 1)
        XCTAssertEqual(wake.count, 1)
        XCTAssertEqual(wake.first?.action, .on)
        XCTAssertEqual(wake.first?.reason, .autoWakeKeyboard)
    }
}
