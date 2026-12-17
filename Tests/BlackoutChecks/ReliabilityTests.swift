import BlackoutCore
import Foundation

final class ReliabilityTests: TestCase {
    private func idleSettings(minutes: Int = 1) -> Settings {
        var settings = baseSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = minutes
        return settings
    }

    @objc func testUnreliableDisplaySnapshotIsFailSafe() {
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: idleSettings(), start: start)
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))

        let unreliable = DisplaySnapshot(
            active: [],
            online: [],
            observationError: "CGGetActiveDisplayList: -1"
        )
        h.snapshot = unreliable
        XCTAssertTrue(h.run(seconds: 120).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))
        XCTAssertNil(h.engine.persisted.lastCommand)
        XCTAssertNil(h.engine.persisted.softwareDisabledTarget)
        XCTAssertEqual(h.engine.manualOff(now: h.now, snapshot: unreliable), .observationUnavailable)
        XCTAssertEqual(h.engine.manualOn(now: h.now, snapshot: unreliable), .observationUnavailable)
    }

    @objc func testRecoveryTargetSurvivesCrashAfterDisableDecision() {
        let settings = idleSettings()
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.count, 1)
        XCTAssertEqual(command.first?.action, .off)

        // The recovery target is already persisted as pending before the system call or its result.
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget, Fixtures.monitor)
        XCTAssertTrue(h.engine.persisted.recoveryUnconfirmed)

        // Simulate a crash at this point and restart while the monitor is still listed:
        // it may late-disconnect after the restart, so the recovery target must survive.
        let stillVisible = Harness(
            settings: settings,
            start: h.now.addingTimeInterval(1),
            snapshot: Fixtures.active,
            persisted: h.engine.persisted
        )
        XCTAssertTrue(stillVisible.tick(by: 2).isEmpty)
        XCTAssertEqual(stillVisible.engine.persisted.softwareDisabledTarget, Fixtures.monitor)
        XCTAssertTrue(stillVisible.engine.persisted.recoveryUnconfirmed)
        stillVisible.snapshot = Fixtures.off
        XCTAssertTrue(stillVisible.tick(by: 1).isEmpty)
        XCTAssertEqual(stillVisible.engine.monitorState, .softwareOff)
        guard case .command = stillVisible.engine.manualOn(now: stillVisible.now, snapshot: stillVisible.snapshot)
        else {
            XCTFail("recovery must remain possible after a late disconnect")
            return
        }

        // Simulate a crash at this point and restart with the monitor gone.
        let restarted = Harness(
            settings: settings,
            start: h.now.addingTimeInterval(1),
            snapshot: Fixtures.off,
            persisted: h.engine.persisted
        )
        XCTAssertTrue(restarted.tick(by: 1).isEmpty)
        XCTAssertEqual(restarted.engine.monitorState, .softwareOff)
        let on = restarted.engine.manualOn(now: restarted.now, snapshot: restarted.snapshot)
        guard case .command(let enable) = on else {
            XCTFail("expected enable command after recovery state restart")
            return
        }
        XCTAssertEqual(enable.action, .on)
        XCTAssertEqual(enable.targetToEnable?.uuid, Fixtures.monitor.uuid)
    }

    @objc func testFailedDisableClearsPendingRecoveryTarget() {
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: idleSettings(), start: start)
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.first?.action, .off)
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget, Fixtures.monitor)

        h.apply(command[0], outcome: .failed(CommandIssue.configureReturned("SLSConfigureDisplayEnabled", -1)))
        XCTAssertNil(h.engine.persisted.softwareDisabledTarget)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))
        XCTAssertFalse(h.engine.autoWakeEligible)
    }

    @objc func testLateDisconnectPreservesRecoveryTarget() {
        let settings = idleSettings()
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: settings, start: start)
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.count, 1)
        let unconfirmed = CommandOutcome.sentUnconfirmed(CommandIssue.displayStillActive)

        // The monitor is still listed right after the timeout. The recovery target must stay:
        // the monitor may disappear on a later poll (late disconnect).
        h.apply(command[0], outcome: unconfirmed)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget, Fixtures.monitor)
        XCTAssertTrue(h.engine.persisted.recoveryUnconfirmed)
        // Keep auto-wake armed: once the late disconnect is observed, input after the
        // automatic turn-off must still be able to wake the monitor.
        XCTAssertTrue(h.engine.autoWakeEligible)

        // Late disconnect on the next reliable poll resolves the operation as off; recovery remains.
        h.snapshot = Fixtures.off
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .softwareOff)
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget, Fixtures.monitor)
        XCTAssertFalse(h.engine.persisted.recoveryUnconfirmed)
        guard case .command = h.engine.manualOn(now: h.now, snapshot: h.snapshot) else {
            XCTFail("manual on must remain possible after a late disconnect")
            return
        }

        // A later physical power-on clears the recovery target.
        h.snapshot = Fixtures.active
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))
        XCTAssertNil(h.engine.persisted.softwareDisabledTarget)
    }

    @objc func testAutoWakeStillWorksAfterLateAutomaticDisconnect() {
        var settings = idleSettings()
        settings.autoWakeMode = .keyboard
        let h = Harness(settings: settings, start: makeDate(2026, 12, 16, 10, 0, 0))
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.first?.action, .off)
        h.apply(command[0], outcome: .sentUnconfirmed(CommandIssue.displayStillActive))
        XCTAssertTrue(h.engine.autoWakeEligible)

        // The monitor disappears later; a key pressed after the turn-off wakes it.
        h.snapshot = Fixtures.off
        h.lastKeyAt = h.now.addingTimeInterval(0.5)
        let wake = h.tick(by: 1)
        XCTAssertEqual(wake.count, 1)
        XCTAssertEqual(wake.first?.action, .on)
        XCTAssertEqual(wake.first?.reason, .autoWakeKeyboard)
        XCTAssertEqual(wake.first?.targetToEnable, Fixtures.monitor)
    }

    @objc func testFailedRepeatedDisableRestoresPreviousRecoveryRecord() {
        var persisted = PersistedEngineState()
        persisted.softwareDisabledTarget = Fixtures.monitor
        persisted.recoveryUnconfirmed = true
        let h = Harness(
            settings: baseSettings(),
            start: makeDate(2026, 12, 16, 10, 0, 0),
            snapshot: Fixtures.activeNewID,
            persisted: persisted
        )
        let off = h.engine.manualOff(now: h.now, snapshot: h.snapshot)
        guard case .command(let command) = off else {
            XCTFail("expected repeated manual turn-off for the same monitor")
            return
        }
        XCTAssertEqual(command.target?.id, Fixtures.monitorNewID.id)
        h.apply(command, outcome: .failed(CommandIssue.configureReturned("SLSConfigureDisplayEnabled", -1)))
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget, Fixtures.monitor)
        XCTAssertTrue(h.engine.persisted.recoveryUnconfirmed)
    }

    @objc func testRecoveryLifecycleKeepsUnconfirmedTargetActiveAndRestoresPreviousOnFailure() {
        let previous = RecoveryState(target: Fixtures.monitor, unconfirmed: true)
        let staged = RecoveryLifecycle.stage(previous: previous, target: Fixtures.monitorNewID)
        XCTAssertEqual(staged, RecoveryState(target: Fixtures.monitorNewID, unconfirmed: true))
        XCTAssertNil(
            RecoveryLifecycle.stage(
                previous: previous,
                target: DisplayDescriptor(id: 4, uuid: "OTHER", vendorID: 1, modelID: 2, name: "Other")
            ))

        let updated = RecoveryLifecycle.updateTarget(staged, actual: Fixtures.monitorNewID)
        XCTAssertEqual(updated?.target.id, Fixtures.monitorNewID.id)

        // A failed repeated turn-off restores the previous unresolved record.
        let failed = RecoveryLifecycle.afterDisable(
            previous: previous,
            staged: staged!,
            outcome: .failed(CommandIssue.configureReturned("SLSConfigureDisplayEnabled", -1))
        )
        XCTAssertEqual(failed, previous)

        // A late disconnect: the target is still active right after an unconfirmed command,
        // so the recovery record must survive an active observation.
        let unconfirmed = RecoveryLifecycle.afterDisable(
            previous: nil,
            staged: staged!,
            outcome: .sentUnconfirmed(CommandIssue.displayStillActive)
        )
        XCTAssertEqual(unconfirmed, RecoveryState(target: Fixtures.monitorNewID, unconfirmed: true))
        XCTAssertEqual(
            RecoveryLifecycle.afterObservation(unconfirmed, snapshot: Fixtures.activeNewID),
            unconfirmed
        )

        // Once the monitor is observably absent, the turn-off is resolved; after a confirmed
        // turn-on with a reliable active snapshot the recovery record may be cleared.
        let absent = RecoveryLifecycle.afterObservation(unconfirmed, snapshot: Fixtures.off)
        XCTAssertEqual(absent, RecoveryState(target: Fixtures.monitorNewID, unconfirmed: false))
        XCTAssertNil(RecoveryLifecycle.afterObservation(absent, snapshot: Fixtures.activeNewID))
        XCTAssertEqual(
            RecoveryLifecycle.afterObservation(
                unconfirmed,
                snapshot: DisplaySnapshot(active: [Fixtures.monitorNewID], online: [], observationError: "-1")
            ),
            unconfirmed
        )
    }

    @objc func testHardwareTestStateDecodesLegacyFileAndRoundTripsUnconfirmed() {
        struct LegacyHardwareTestState: Codable {
            var target: DisplayDescriptor
            var disabledAt: Date
        }
        let date = makeDate(2026, 12, 16, 10, 0, 0)
        let legacyData = try! JSONCoding.makeEncoder().encode(
            LegacyHardwareTestState(target: Fixtures.monitor, disabledAt: date))
        let legacy = try! JSONCoding.makeDecoder().decode(HardwareTestState.self, from: legacyData)
        XCTAssertEqual(legacy.target, Fixtures.monitor)
        // Legacy records without confirmation information are treated conservatively.
        XCTAssertTrue(legacy.unconfirmed)
        XCTAssertEqual(legacy.recoveryState.unconfirmed, true)

        let pending = HardwareTestState(
            recovery: RecoveryState(target: Fixtures.monitorNewID, unconfirmed: true),
            disabledAt: date
        )
        let pendingData = try! JSONCoding.makeEncoder().encode(pending)
        let decoded = try! JSONCoding.makeDecoder().decode(HardwareTestState.self, from: pendingData)
        XCTAssertEqual(decoded, pending)
        XCTAssertTrue(decoded.unconfirmed)
    }

    @objc func testRecoveryTargetIsClearedAfterLegitimateDisconnectIsConfirmed() {
        let settings = idleSettings()
        let h = Harness(settings: settings, start: makeDate(2026, 12, 16, 10, 0, 0))
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let command = h.tick(by: 1)
        h.apply(command[0])
        XCTAssertEqual(h.engine.monitorState, .softwareOff)
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget, Fixtures.monitor)
        XCTAssertFalse(h.engine.persisted.recoveryUnconfirmed)

        h.snapshot = Fixtures.active
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertNil(h.engine.persisted.softwareDisabledTarget)
    }

    @objc func testPendingRecoveryCannotBeOverwrittenByAnotherDisplay() {
        let other = DisplayDescriptor(
            id: 9,
            uuid: "OTHER-MONITOR-UUID",
            vendorID: 0x1234,
            modelID: 0x5678,
            serialNumber: 42,
            name: "Other"
        )
        var persisted = PersistedEngineState()
        persisted.softwareDisabledTarget = Fixtures.monitor
        let h = Harness(
            settings: idleSettings(),
            start: makeDate(2026, 12, 16, 10, 0, 0),
            snapshot: DisplaySnapshot(active: [other], online: [other]),
            persisted: persisted
        )
        // Automatic idle must not overwrite the unresolved recovery target of monitor A.
        XCTAssertTrue(h.run(seconds: 300).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .active(other))
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget, Fixtures.monitor)
        XCTAssertEqual(h.engine.manualOff(now: h.now, snapshot: h.snapshot), .recoveryPending)
        XCTAssertEqual(
            h.engine.manualOn(now: h.now, snapshot: h.snapshot),
            .alreadyActive
        )
    }

    @objc func testStoredRecoveryTargetIsPreservedInAmbiguousState() {
        let second = DisplayDescriptor(id: 4, uuid: "SECOND", vendorID: 1, modelID: 2, name: "Second")
        let snapshot = DisplaySnapshot(
            active: [Fixtures.monitor, second],
            online: [Fixtures.monitor, second]
        )
        var persisted = PersistedEngineState()
        persisted.softwareDisabledTarget = Fixtures.monitorNewID
        let h = Harness(
            settings: baseSettings(),
            start: makeDate(2026, 12, 16, 10, 0, 0),
            snapshot: snapshot,
            persisted: persisted
        )
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.monitorState, .ambiguous(count: 2))
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget, Fixtures.monitorNewID)
    }

    @objc func testIdleNeverFiresWhenInputActivityIsUnavailable() {
        var settings = baseSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 1
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let configuration = EngineConfiguration(calendarProvider: { makeCalendar() })
        var engine = RulesEngine(settings: settings, now: start, configuration: configuration)
        var now = start
        var commands: [Command] = []
        for _ in 0..<120 {
            now = now.addingTimeInterval(1)
            commands.append(
                contentsOf: engine.tick(
                    now: now,
                    snapshot: Fixtures.active,
                    activity: ActivitySnapshot()
                ))
        }
        XCTAssertTrue(commands.isEmpty)
        XCTAssertNil(engine.persisted.lastCommand)
    }

    @objc func testStrictScheduleStillFiresWhenInputActivityIsUnavailable() {
        var settings = baseSettings()
        settings.scheduleEnabled = true
        settings.scheduleMinuteOfDay = 3 * 60
        let start = makeDate(2026, 12, 16, 2, 59, 58)
        let configuration = EngineConfiguration(calendarProvider: { makeCalendar() })
        var engine = RulesEngine(settings: settings, now: start, configuration: configuration)
        var now = start
        var commands: [Command] = []
        for _ in 0..<5 {
            now = now.addingTimeInterval(1)
            commands.append(
                contentsOf: engine.tick(
                    now: now,
                    snapshot: Fixtures.active,
                    activity: ActivitySnapshot()
                ))
        }
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(commands.first?.action, .off)
        XCTAssertEqual(commands.first?.reason, .strictSchedule)
    }

    @objc func testRecoveryReplacementRequiresSameMonitor() {
        let other = DisplayDescriptor(id: 4, uuid: "OTHER", vendorID: 1, modelID: 2, name: "Other")
        XCTAssertTrue(canReplaceRecoveryTarget(existing: nil, with: Fixtures.monitor))
        XCTAssertTrue(canReplaceRecoveryTarget(existing: Fixtures.monitor, with: Fixtures.monitorNewID))
        XCTAssertFalse(canReplaceRecoveryTarget(existing: Fixtures.monitor, with: other))
    }

    @objc func testDisableRejectsChangedDisplayTopology() {
        let target = Fixtures.monitor
        let actual = Fixtures.monitorNewID
        XCTAssertEqual(
            resolveDisableTarget(matching: target, in: DisplaySnapshot(active: [actual], online: [actual])),
            .ready(actual)
        )

        let second = DisplayDescriptor(id: 5, uuid: "SECOND", vendorID: 1, modelID: 2, name: "Second")
        let ambiguous = DisplaySnapshot(active: [target, second], online: [target, second])
        XCTAssertEqual(
            resolveDisableTarget(matching: target, in: ambiguous),
            .failed(CommandIssue.displayAmbiguous(2))
        )
        let other = DisplayDescriptor(id: 9, uuid: "OTHER", vendorID: 7, modelID: 8, name: "Other")
        XCTAssertEqual(
            resolveDisableTarget(matching: target, in: DisplaySnapshot(active: [other], online: [other])),
            .failed(CommandIssue.displayChanged)
        )
        XCTAssertEqual(
            resolveDisableTarget(matching: target, in: Fixtures.off),
            .failed(CommandIssue.displayNotFound)
        )
        let unreliable = DisplaySnapshot(
            active: [target],
            online: [target],
            observationError: "CGGetActiveDisplayList: -1"
        )
        XCTAssertEqual(
            resolveDisableTarget(matching: target, in: unreliable),
            .failed(CommandIssue.displayObservationFailed("CGGetActiveDisplayList: -1"))
        )
    }

    @objc func testRecoveryUsesActualExecutedDisplayID() {
        let settings = idleSettings()
        let h = Harness(
            settings: settings,
            start: makeDate(2026, 12, 16, 10, 0, 0),
            snapshot: Fixtures.active
        )
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.first?.action, .off)
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget?.id, Fixtures.monitor.id)

        // The engine planned ID 3; immediately before the syscall the display resolved to ID 9.
        h.engine.updatePendingDisableTarget(Fixtures.monitorNewID)
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget?.id, Fixtures.monitorNewID.id)
        h.apply(command[0], outcome: .sentUnconfirmed(CommandIssue.displayStillActive))
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget?.id, Fixtures.monitorNewID.id)
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget?.uuid, Fixtures.monitor.uuid)
    }

    @objc func testRecoveryWriteFailureRestoresPreviousRecoveryState() {
        let settings = idleSettings()
        let h = Harness(
            settings: settings,
            start: makeDate(2026, 12, 16, 10, 0, 0),
            snapshot: Fixtures.active
        )
        XCTAssertTrue(h.run(seconds: 59).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.first?.action, .off)
        XCTAssertTrue(h.engine.persisted.recoveryUnconfirmed)

        // DisplayService returns this outcome when the pre-syscall recovery save fails:
        // the staged target must be rolled back and auto-wake must not be armed.
        h.apply(command[0], outcome: .failed(CommandIssue.recoveryStateSaveFailed))
        XCTAssertNil(h.engine.persisted.softwareDisabledTarget)
        XCTAssertFalse(h.engine.persisted.recoveryUnconfirmed)
        XCTAssertFalse(h.engine.autoWakeEligible)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))
    }

    @objc func testUnreliableEnableDoesNotClearRecovery() {
        var persisted = PersistedEngineState()
        persisted.softwareDisabledTarget = Fixtures.monitor
        let h = Harness(
            settings: baseSettings(),
            start: makeDate(2026, 12, 16, 10, 0, 0),
            snapshot: Fixtures.off,
            persisted: persisted
        )
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        let on = h.engine.manualOn(now: h.now, snapshot: h.snapshot)
        guard case .command(let command) = on else {
            XCTFail("expected enable command")
            return
        }
        h.snapshot = DisplaySnapshot(
            active: [],
            online: [],
            observationError: "CGGetOnlineDisplayList: -1"
        )
        h.apply(command, outcome: .sentUnconfirmed(CommandIssue.displayNotAppeared))
        XCTAssertEqual(h.engine.persisted.softwareDisabledTarget, Fixtures.monitor)
    }

    @objc func testSettingsInvalidateMatchingAutomaticCommandReasons() {
        var settings = Settings()
        XCTAssertFalse(settings.allowsAutomaticCommand(.idle))
        XCTAssertFalse(settings.allowsAutomaticCommand(.nightIdle))
        XCTAssertFalse(settings.allowsAutomaticCommand(.strictSchedule))
        XCTAssertFalse(settings.allowsAutomaticCommand(.autoWakeKeyboard))
        XCTAssertFalse(settings.allowsAutomaticCommand(.autoWakeMouse))
        XCTAssertTrue(settings.allowsAutomaticCommand(.manual))

        settings.idleEnabled = true
        settings.scheduleEnabled = true
        settings.autoWakeMode = .keyboard
        XCTAssertTrue(settings.allowsAutomaticCommand(.idle))
        XCTAssertFalse(settings.allowsAutomaticCommand(.nightIdle))
        XCTAssertTrue(settings.allowsAutomaticCommand(.strictSchedule))
        XCTAssertTrue(settings.allowsAutomaticCommand(.autoWakeKeyboard))
        XCTAssertFalse(settings.allowsAutomaticCommand(.autoWakeMouse))

        settings.autoWakeMode = .keyboardAndMouse
        XCTAssertTrue(settings.allowsAutomaticCommand(.autoWakeKeyboard))
        XCTAssertTrue(settings.allowsAutomaticCommand(.autoWakeMouse))

        settings.autoWakeMode = .off
        XCTAssertFalse(settings.allowsAutomaticCommand(.autoWakeKeyboard))
        XCTAssertFalse(settings.allowsAutomaticCommand(.autoWakeMouse))
    }
}
