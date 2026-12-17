import BlackoutCore
import Foundation

final class ExceptionAndPauseTests: TestCase {
    private func idleSettings(minutes: Int = 15) -> Settings {
        var s = baseSettings()
        s.idleEnabled = true
        s.idleTimeoutMinutes = minutes
        return s
    }

    @objc func testExceptionDuringLongAbsenceRequiresFullFreshTimeoutAfterEnd() {
        let h = Harness(settings: idleSettings(), start: makeDate(2026, 12, 16, 10, 0, 0))
        h.rawExceptions = [.video(appName: "TestApp", assertion: "Google Chrome — Video Wake Lock")]

        XCTAssertTrue(h.run(seconds: 3_600).isEmpty)  // a whole hour of no input
        XCTAssertEqual(h.engine.activeExceptions.count, 1)
        XCTAssertNil(h.engine.idleRemaining(at: h.now))

        // Film ended: the first tick after the exception ends must not disconnect immediately.
        h.rawExceptions = []
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertTrue(h.engine.activeExceptions.isEmpty)
        XCTAssertTrue(h.run(seconds: 898).isEmpty)
        let command = h.tick(by: 1)  // still 899s after the first post-exception poll
        XCTAssertTrue(command.isEmpty)
        let timeout = h.tick(by: 1)  // 900s after the timer resumed
        XCTAssertEqual(timeout.count, 1)
        XCTAssertEqual(timeout.first?.reason, .idle)
        XCTAssertEqual(h.now, makeDate(2026, 12, 16, 11, 0, 1).addingTimeInterval(900))
    }

    @objc func testOverlappingExceptionsKeepTimerPausedUntilLastOneEnds() {
        let h = Harness(settings: idleSettings(), start: makeDate(2026, 12, 16, 10, 0, 0))
        h.rawExceptions = [
            .video(appName: "TestApp", assertion: "video"), .call(appName: "microphone", englishName: "microphone"),
        ]
        XCTAssertTrue(h.run(seconds: 1_000).isEmpty)

        h.rawExceptions = [.call(appName: "microphone", englishName: "microphone")]
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertTrue(h.run(seconds: 500).isEmpty)

        h.rawExceptions = []
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertTrue(h.run(seconds: 899).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.count, 1)
        XCTAssertEqual(command.first?.reason, .idle)
    }

    @objc func testExceptionDoesNotPowerOnPreviouslyDisconnectedMonitor() {
        let h = Harness(settings: idleSettings(), start: makeDate(2026, 12, 16, 10, 0, 0))
        XCTAssertTrue(h.run(seconds: 899).isEmpty)
        let off = h.tick(by: 1)
        XCTAssertEqual(off.count, 1)
        h.apply(off[0])
        XCTAssertEqual(h.engine.monitorState, .softwareOff)

        h.rawExceptions = [.video(appName: "TestApp", assertion: "video")]
        XCTAssertTrue(h.run(seconds: 1_200).isEmpty)
        XCTAssertFalse(h.engine.monitorState.isActive)
        XCTAssertNotNil(h.engine.persisted.softwareDisabledTarget)

        h.rawExceptions = []
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertTrue(h.run(seconds: 1_200).isEmpty)
        XCTAssertFalse(h.engine.monitorState.isActive)
    }

    @objc func testExceptionFilterHonoursTogglesAndSelectedAppRules() {
        var settings = baseSettings()
        settings.selectedApps = [
            SelectedAppRule(bundleIdentifier: "com.example.A", name: "App A", mode: .active),
            SelectedAppRule(bundleIdentifier: "com.example.B", name: "App B", mode: .running),
        ]
        let raw: [IdleException] = [
            .video(appName: "TestApp", assertion: "v"),
            .call(appName: "c", englishName: "c"),
            .screenShare(appName: "s", process: "CptHost"),
            .selectedApp(name: "App A", bundleID: "com.example.A", mode: .active),
            .selectedApp(name: "App A", bundleID: "com.example.A", mode: .running),
        ]
        // Mismatched selected-app mode is filtered out; the other three categories pass.
        XCTAssertEqual(filterExceptions(raw, settings: settings).count, 4)

        settings.videoExceptionEnabled = false
        settings.callExceptionEnabled = false
        settings.screenShareExceptionEnabled = false
        settings.selectedAppsExceptionEnabled = false
        XCTAssertTrue(filterExceptions(raw, settings: settings).isEmpty)

        settings.selectedAppsExceptionEnabled = true
        XCTAssertEqual(
            filterExceptions(raw, settings: settings),
            [.selectedApp(name: "App A", bundleID: "com.example.A", mode: .active)]
        )
    }

    @objc func testSelectedAppsActiveAndRunningModes() {
        var settings = baseSettings()
        settings.selectedApps = [
            SelectedAppRule(bundleIdentifier: "com.example.A", name: "App A", mode: .active),
            SelectedAppRule(bundleIdentifier: "com.example.B", name: "App B", mode: .running),
        ]

        // App A is frontmost, App B is running in the background.
        let running = [
            RunningAppInfo(bundleIdentifier: "com.example.A", name: "App A", isActive: true),
            RunningAppInfo(bundleIdentifier: "com.example.B", name: "App B", isActive: false),
        ]
        XCTAssertEqual(
            selectedAppExceptions(settings: settings, runningApps: running),
            [
                .selectedApp(name: "App A", bundleID: "com.example.A", mode: .active),
                .selectedApp(name: "App B", bundleID: "com.example.B", mode: .running),
            ]
        )

        // App A is in the background now: "active" rule stops matching, "running" rule keeps matching.
        let background = [
            RunningAppInfo(bundleIdentifier: "com.example.A", name: "App A", isActive: false),
            RunningAppInfo(bundleIdentifier: "com.example.B", name: "App B", isActive: true),
        ]
        XCTAssertEqual(
            selectedAppExceptions(settings: settings, runningApps: background),
            [.selectedApp(name: "App B", bundleID: "com.example.B", mode: .running)]
        )

        // App B is not running at all.
        let onlyA = [RunningAppInfo(bundleIdentifier: "com.example.A", name: "App A", isActive: false)]
        XCTAssertTrue(selectedAppExceptions(settings: settings, runningApps: onlyA).isEmpty)

        // A disabled rule does not match; an active rule in active mode needs the frontmost app.
        settings.selectedApps[0].enabled = false
        settings.selectedApps[1].mode = .active
        let backgroundB = [RunningAppInfo(bundleIdentifier: "com.example.B", name: "App B", isActive: false)]
        XCTAssertTrue(selectedAppExceptions(settings: settings, runningApps: backgroundB).isEmpty)
        let activeB = [RunningAppInfo(bundleIdentifier: "com.example.B", name: "App B", isActive: true)]
        XCTAssertEqual(
            selectedAppExceptions(settings: settings, runningApps: activeB),
            [.selectedApp(name: "App B", bundleID: "com.example.B", mode: .active)]
        )
        // The master switch disables everything.
        settings.selectedAppsExceptionEnabled = false
        XCTAssertTrue(selectedAppExceptions(settings: settings, runningApps: activeB).isEmpty)
    }

    @objc func testSelectedAppExceptionPausesIdleAndUsesBothModes() {
        var settings = idleSettings(minutes: 5)
        settings.selectedApps = [
            SelectedAppRule(bundleIdentifier: "com.example.A", name: "App A", mode: .active)
        ]
        let h = Harness(settings: settings, start: makeDate(2026, 12, 16, 10, 0, 0))
        let activeException: [IdleException] = [
            .selectedApp(name: "App A", bundleID: "com.example.A", mode: .active)
        ]

        // Active mode pauses while matching.
        h.rawExceptions = activeException
        XCTAssertTrue(h.run(seconds: 600).isEmpty)

        // Wrong mode for the configured rule is filtered: timer gets a fresh timeout and fires.
        h.rawExceptions = [.selectedApp(name: "App A", bundleID: "com.example.A", mode: .running)]
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertTrue(h.engine.activeExceptions.isEmpty)
        XCTAssertTrue(h.run(seconds: 299).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.count, 1)
        XCTAssertEqual(command.first?.reason, .idle)
    }

    @objc func testTimedPauseExpiresAndRequiresFullFreshTimeout() {
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: idleSettings(), start: start)
        h.engine.pause(for: 600, now: start)
        XCTAssertEqual(h.engine.pauseStatus(at: start), .until(start.addingTimeInterval(600)))

        XCTAssertTrue(h.run(seconds: 599).isEmpty)  // 10:09:59
        XCTAssertEqual(h.engine.pauseStatus(at: h.now), .until(start.addingTimeInterval(600)))
        let expiryTick = h.tick(by: 1)  // 10:10:00, pause expires
        XCTAssertTrue(expiryTick.isEmpty)
        XCTAssertEqual(h.engine.pauseStatus(at: h.now), .none)
        XCTAssertEqual(h.engine.effectiveIdle, 0, accuracy: 0.001)
        XCTAssertFalse(h.engine.idleCycleCompleted)

        // No immediate disconnect from the stale 10-minute idle.
        XCTAssertTrue(h.run(seconds: 899).isEmpty)  // 10:24:59
        let command = h.tick(by: 1)  // 10:25:00
        XCTAssertEqual(command.count, 1)
        XCTAssertEqual(command.first?.reason, .idle)
        XCTAssertEqual(h.now, start.addingTimeInterval(600 + 900))
    }

    @objc func testIndefinitePauseAndManualResumeStartNewCycle() {
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: idleSettings(), start: start)
        h.engine.pause(for: nil, now: start)
        XCTAssertEqual(h.engine.pauseStatus(at: start), .indefinite)
        XCTAssertTrue(h.run(seconds: 1_800).isEmpty)  // 30 minutes, raw idle is far over timeout
        XCTAssertEqual(h.engine.pauseStatus(at: h.now), .indefinite)

        h.engine.resume(now: h.now)
        XCTAssertEqual(h.engine.pauseStatus(at: h.now), .none)
        XCTAssertFalse(h.engine.idleCycleCompleted)
        XCTAssertTrue(h.tick(by: 1).isEmpty)  // 10:30:01
        XCTAssertTrue(h.run(seconds: 898).isEmpty)
        let command = h.tick(by: 1)  // 10:45:00, 900s after resume
        XCTAssertEqual(command.count, 1)
        XCTAssertEqual(command.first?.reason, .idle)
        XCTAssertEqual(h.now, start.addingTimeInterval(1_800 + 900))
    }

    @objc func testPauseSuppressesStrictScheduleAndDoesNotBackfillAfterExpiry() {
        var settings = baseSettings()
        settings.scheduleEnabled = true
        settings.scheduleMinuteOfDay = 3 * 60
        let start = makeDate(2026, 12, 16, 2, 59, 50)
        let h = Harness(settings: settings, start: start)
        h.engine.pause(for: 60, now: start)  // until 03:00:50, schedule at 03:00 is missed

        XCTAssertTrue(h.run(seconds: 70).isEmpty)  // now 03:01:00, pause expired
        XCTAssertEqual(h.engine.pauseStatus(at: h.now), .none)
        XCTAssertNil(h.engine.persisted.lastHandledScheduleKey)
        XCTAssertTrue(h.run(seconds: 120).isEmpty)

        let nextDay = makeDate(2026, 12, 17, 3, 0, 0)
        XCTAssertTrue(h.run(until: nextDay.addingTimeInterval(-1), step: 5).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.count, 1)
        XCTAssertEqual(command.first?.reason, .strictSchedule)
        XCTAssertEqual(h.engine.persisted.lastHandledScheduleKey, "2026-12-17T03:00")
    }

    @objc func testManualCommandsWorkDuringPauseAndExceptions() {
        var settings = idleSettings()
        settings.scheduleEnabled = true
        settings.scheduleMinuteOfDay = 3 * 60
        let start = makeDate(2026, 12, 16, 2, 59, 55)
        let h = Harness(settings: settings, start: start)
        h.rawExceptions = [
            .video(appName: "TestApp", assertion: "video"), .call(appName: "microphone", englishName: "microphone"),
        ]
        h.engine.pause(for: nil, now: start)

        // Manual off ignores both pause and active exceptions.
        let manualOff = h.performManualOff()
        XCTAssertEqual(manualOff?.action, .off)
        XCTAssertEqual(manualOff?.reason, .manual)
        XCTAssertEqual(h.engine.monitorState, .softwareOff)
        XCTAssertEqual(h.engine.persisted.lastCommand?.outcome, .confirmed)

        // The strict schedule moment passes during the pause without generating a command.
        XCTAssertTrue(h.run(seconds: 20).isEmpty)

        // Manual on is also an explicit command and works during pause.
        let manualOn = h.performManualOn()
        XCTAssertEqual(manualOn?.action, .on)
        XCTAssertEqual(manualOn?.reason, .manual)
        XCTAssertEqual(h.engine.monitorState, .active(Fixtures.monitor))

        // Still paused: no automatic disconnect afterwards.
        XCTAssertTrue(h.run(seconds: 1_000).isEmpty)
        XCTAssertEqual(h.engine.pauseStatus(at: h.now), .indefinite)
    }

    @objc func testSwitchingRulesOnStartsFreshIdleCycle() {
        let start = makeDate(2026, 12, 16, 10, 0, 0)
        let h = Harness(settings: baseSettings(), start: start)
        XCTAssertTrue(h.run(seconds: 1_200).isEmpty)  // 20 minutes pass while the rule is off

        var settings = baseSettings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 5
        h.engine.updateSettings(settings, now: h.now)
        XCTAssertTrue(h.tick(by: 1).isEmpty)
        XCTAssertEqual(h.engine.effectiveIdle, 1, accuracy: 0.001)
        XCTAssertTrue(h.run(seconds: 298).isEmpty)
        let command = h.tick(by: 1)
        XCTAssertEqual(command.count, 1)
        XCTAssertEqual(command.first?.reason, .idle)
    }
}
