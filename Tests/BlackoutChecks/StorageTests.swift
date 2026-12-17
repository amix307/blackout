import BlackoutCore
import Foundation

final class StorageTests: TestCase {
    private func makeTempStore() -> (store: FileStore, directory: URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "blackout-tests-\(UUID().uuidString)", isDirectory: true)
        return (FileStore(directoryURL: dir), dir)
    }

    private func loadedSettings(_ result: LoadResult<Settings>) -> (settings: Settings, issues: [String])? {
        if case .loaded(let settings, let issues) = result { return (settings, issues) }
        return nil
    }

    private func loadedState(_ result: LoadResult<PersistedEngineState>) -> (
        state: PersistedEngineState, issues: [String]
    )? {
        if case .loaded(let state, let issues) = result { return (state, issues) }
        return nil
    }

    @objc func testSettingsAndStateRoundTrip() {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        var settings = Settings()
        settings.idleEnabled = true
        settings.idleTimeoutMinutes = 7
        settings.nightIdleEnabled = true
        settings.nightStartMinute = 22 * 60 + 30
        settings.nightEndMinute = 6 * 60 + 15
        settings.nightTimeoutMinutes = 3
        settings.scheduleEnabled = true
        settings.scheduleMinuteOfDay = 4 * 60 + 45
        settings.scheduleWeekdays = [1, 3, 5]
        settings.videoExceptionEnabled = false
        settings.autoWakeMode = .keyboard
        settings.selectedApps = [
            SelectedAppRule(bundleIdentifier: "com.example.App", name: "App", mode: .running)
        ]
        try! store.saveSettings(settings)
        let loadedSettingsResult = loadedSettings(store.loadSettings())
        XCTAssertEqual(loadedSettingsResult?.settings, settings)
        XCTAssertEqual(loadedSettingsResult?.issues, [])

        var state = PersistedEngineState()
        let at = makeDate(2026, 12, 16, 3, 0, 0)
        state.lastHandledScheduleKey = "2026-12-16T03:00"
        state.lastHandledScheduleAt = at
        state.softwareDisabledTarget = Fixtures.monitor
        state.pauseUntil = at.addingTimeInterval(1_800)
        state.lastCommand = CommandRecord(
            action: .off,
            reason: .strictSchedule,
            startedAt: at,
            finishedAt: at.addingTimeInterval(0.5),
            outcome: .confirmed,
            displayName: "34R83Q"
        )
        try! store.saveState(state)
        let loadedStateResult = loadedState(store.loadState())
        XCTAssertEqual(loadedStateResult?.state, state)
        XCTAssertEqual(loadedStateResult?.state.lastCommand?.outcome, .confirmed)
        XCTAssertEqual(loadedStateResult?.state.softwareDisabledTarget?.uuid, Fixtures.monitor.uuid)
    }

    @objc func testMissingSettingsKeysFallBackToDefaults() {
        let json = #"{"idleEnabled": true}"#.data(using: .utf8)!
        let decoded = try! JSONDecoder().decode(Settings.self, from: json)
        XCTAssertTrue(decoded.idleEnabled)
        XCTAssertEqual(decoded.idleTimeoutMinutes, 15)
        XCTAssertEqual(decoded.nightTimeoutMinutes, 2)
        XCTAssertEqual(decoded.scheduleMinuteOfDay, 23 * 60)
        XCTAssertEqual(decoded.autoWakeMode, .off)
        XCTAssertEqual(decoded.offHotKey, .defaultOff)
        XCTAssertEqual(decoded.enableHotKey, .defaultOn)
        XCTAssertFalse(decoded.scheduleEnabled)
    }

    @objc func testCorruptFilesAreReportedQuarantinedAndDefaultsGenerated() {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try! Data("not json".utf8).write(to: store.settingsURL)
        try! Data("not json".utf8).write(to: store.stateURL)

        guard case .corrupted(let settingsMessage) = store.loadSettings() else {
            XCTFail("settings.json should be reported as corrupted")
            return
        }
        XCTAssertFalse(settingsMessage.isEmpty)
        guard case .corrupted(let stateMessage) = store.loadState() else {
            XCTFail("state.json should be reported as corrupted")
            return
        }
        XCTAssertFalse(stateMessage.isEmpty)

        let settingsBackup = store.quarantine(store.settingsURL)
        let stateBackup = store.quarantine(store.stateURL)
        XCTAssertNotNil(settingsBackup)
        XCTAssertNotNil(stateBackup)
        XCTAssertTrue(FileManager.default.fileExists(atPath: settingsBackup?.path ?? ""))
        XCTAssertTrue(FileManager.default.fileExists(atPath: stateBackup?.path ?? ""))
        XCTAssertTrue(settingsBackup?.lastPathComponent.contains("settings.json.corrupt-") ?? false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.settingsURL.path))
        XCTAssertEqual(store.loadSettings(), .missing)
        XCTAssertEqual(store.loadState(), .missing)
    }

    @objc func testWrongTypedFieldFallsBackWithoutResettingOtherFields() {
        let json = #"{"idleEnabled": true, "idleTimeoutMinutes": "abc", "autoWakeMode": "warp", "language": "en"}"#
            .data(using: .utf8)!
        let issues = DecodeIssues()
        let decoded = try! JSONCoding.makeDecoder(issues: issues).decode(Settings.self, from: json)
        XCTAssertTrue(decoded.idleEnabled)
        XCTAssertEqual(decoded.idleTimeoutMinutes, 15)
        XCTAssertEqual(decoded.autoWakeMode, .off)
        XCTAssertEqual(decoded.language, .english)
        XCTAssertEqual(issues.messages.count, 2)
        XCTAssertTrue(issues.messages.contains { $0.hasPrefix("idleTimeoutMinutes:") })
        XCTAssertTrue(issues.messages.contains { $0.hasPrefix("autoWakeMode:") })
    }

    @objc func testCleanHotkeyNullPersistsWhileMissingKeyUsesDefault() {
        var settings = Settings()
        settings.enableHotKey = nil
        let data = try! JSONEncoder().encode(settings)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\"enableHotKey\":null"))
        let decoded = try! JSONDecoder().decode(Settings.self, from: data)
        XCTAssertNil(decoded.enableHotKey)
        XCTAssertEqual(decoded.offHotKey, .defaultOff)

        // Old settings files without the key still get the default turn-on hotkey.
        let old = #"{"idleEnabled": true}"#.data(using: .utf8)!
        let oldDecoded = try! JSONDecoder().decode(Settings.self, from: old)
        XCTAssertEqual(oldDecoded.enableHotKey, .defaultOn)
    }

    @objc func testLegacyHotkeyDisplayKeyIsIgnored() {
        let json =
            #"{"offHotKey": {"keyCode": 46, "modifiers": 6400, "display": "⌃⌥⌘M"}, "enableHotKey": {"keyCode": 46, "modifiers": 6912, "display": "⇧⌃⌥⌘M"}}"#
            .data(using: .utf8)!
        let decoded = try! JSONDecoder().decode(Settings.self, from: json)
        XCTAssertEqual(decoded.offHotKey, .defaultOff)
        XCTAssertEqual(decoded.enableHotKey, .defaultOn)
    }

    @objc func testSettingsNormalizesOutOfRangeValues() {
        let json =
            #"{"idleTimeoutMinutes": 0, "nightTimeoutMinutes": 99999, "nightStartMinute": 1500, "nightEndMinute": -30, "scheduleMinuteOfDay": 1441, "scheduleWeekdays": [0, 1, 8, 7]}"#
            .data(using: .utf8)!
        let decoded = try! JSONDecoder().decode(Settings.self, from: json)
        XCTAssertEqual(decoded.idleTimeoutMinutes, 1)
        XCTAssertEqual(decoded.nightTimeoutMinutes, 720)
        XCTAssertEqual(decoded.nightStartMinute, 60)
        XCTAssertEqual(decoded.nightEndMinute, 1410)
        XCTAssertEqual(decoded.scheduleMinuteOfDay, 1)
        XCTAssertEqual(decoded.scheduleWeekdays, [1, 7])
    }

    @objc func testCorruptSingleStateFieldPreservesOtherState() {
        let json =
            #"{"lastCommand": "broken", "lastHandledScheduleKey": "2026-12-16T03:00", "pauseIndefinitely": true}"#.data(
                using: .utf8)!
        let issues = DecodeIssues()
        let decoded = try! JSONCoding.makeDecoder(issues: issues).decode(PersistedEngineState.self, from: json)
        XCTAssertNil(decoded.lastCommand)
        XCTAssertEqual(decoded.lastHandledScheduleKey, "2026-12-16T03:00")
        XCTAssertTrue(decoded.pauseIndefinitely)
        XCTAssertEqual(issues.messages.count, 1)
        XCTAssertTrue(issues.messages[0].hasPrefix("lastCommand:"))
    }

    @objc func testFileLoggerAppendsTailsRotatesAndHandlesUTF8() {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let logURL = store.logURL
        let logger = FileLogger(fileURL: logURL, maxBytes: 4096)
        XCTAssertTrue(logger.log("first"))
        XCTAssertTrue(logger.log("second"))
        let text = logger.tail()
        XCTAssertTrue(text.contains("first"))
        XCTAssertTrue(text.contains("second"))

        // A tail cut must start on a line boundary and keep multibyte text intact.
        for index in 0..<80 {
            XCTAssertTrue(logger.log("строка \(index): монитор отключён — проверка"))
        }
        let rotated = logURL.appendingPathExtension("1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: rotated.path))
        let tail = logger.tail(maxBytes: 200)
        XCTAssertFalse(tail.hasPrefix("..."))
        XCTAssertTrue(tail.hasSuffix("\n"))
        let lastLine = tail.split(separator: "\n").last.map(String.init) ?? ""
        XCTAssertTrue(lastLine.contains("монитор отключён"))
        XCTAssertFalse(tail.contains("\u{FFFD}"), "tail must not split a UTF-8 sequence")
        XCTAssertLessThanOrEqual(tail.utf8.count, 200)

        // A single long line without newlines still yields valid UTF-8 at the cut.
        let longURL = dir.appendingPathComponent("long.log")
        let longLogger = FileLogger(fileURL: longURL, maxBytes: 1_000_000)
        XCTAssertTrue(longLogger.log(String(repeating: "монитор ", count: 80)))
        let longTail = longLogger.tail(maxBytes: 101)
        XCTAssertFalse(longTail.contains("\u{FFFD}"))
        XCTAssertLessThanOrEqual(longTail.utf8.count, 101)
        XCTAssertTrue(longTail.hasSuffix("монитор \n"))
        XCTAssertEqual(longLogger.tail(maxBytes: 0), "")
        XCTAssertEqual(longLogger.tail(maxBytes: -5), "")
    }
}
