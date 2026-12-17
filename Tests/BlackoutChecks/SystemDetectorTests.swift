import BlackoutCore
import BlackoutSystem
import Foundation

final class SystemDetectorTests: TestCase {
    private func displayAssertion(
        bundle: String?,
        name: String,
        assertType: String = "NoDisplaySleepAssertion",
        trueType: String = "PreventUserIdleDisplaySleep"
    ) -> PowerAssertion {
        PowerAssertion(
            pid: 100,
            processName: "Test",
            bundleIdentifier: bundle,
            assertName: name,
            assertType: assertType,
            trueType: trueType
        )
    }

    private func audioProcess(bundle: String, input: Bool, output: Bool = false) -> CoreAudioProcess {
        CoreAudioProcess(
            objectID: 1,
            pid: 10,
            bundleIdentifier: bundle,
            isRunning: input || output,
            isRunningInput: input,
            isRunningOutput: output
        )
    }

    @objc func testVideoDetectorMatchesOnlyVerifiedVideoAssertions() {
        let chromeVideo = displayAssertion(bundle: "com.google.Chrome", name: "Video Wake Lock")
        XCTAssertEqual(
            VideoDetector.detect(in: [chromeVideo]),
            [.video(appName: "Google Chrome", assertion: "Video Wake Lock")]
        )

        // Audio-only playback uses a non-display assertion and must not pause idle timers.
        let chromeAudio = displayAssertion(
            bundle: "com.google.Chrome",
            name: "Playing audio",
            assertType: "NoIdleSleepAssertion",
            trueType: "PreventUserIdleSystemSleep"
        )
        XCTAssertTrue(VideoDetector.detect(in: [chromeAudio]).isEmpty)

        let firefoxVideo = displayAssertion(bundle: "org.mozilla.firefox", name: "video-playing")
        XCTAssertEqual(
            VideoDetector.detect(in: [firefoxVideo]),
            [.video(appName: "Firefox", assertion: "video-playing")]
        )
        let firefoxAudio = displayAssertion(
            bundle: "org.mozilla.firefox",
            name: "audio-playing",
            assertType: "NoIdleSleepAssertion",
            trueType: "PreventUserIdleSystemSleep"
        )
        XCTAssertTrue(VideoDetector.detect(in: [firefoxAudio]).isEmpty)

        // Right assertion name but a system-sleep (not display-sleep) assertion is not video.
        let wrongTrueType = displayAssertion(
            bundle: "com.google.Chrome",
            name: "Video Wake Lock",
            assertType: "NoIdleSleepAssertion",
            trueType: "PreventUserIdleSystemSleep"
        )
        XCTAssertTrue(VideoDetector.detect(in: [wrongTrueType]).isEmpty)
        // Missing bundle identifier cannot be attributed to a known app.
        let noBundle = displayAssertion(bundle: nil, name: "Video Wake Lock")
        XCTAssertTrue(VideoDetector.detect(in: [noBundle]).isEmpty)
        // Unknown app with a matching-looking name is not guessed.
        let unknownApp = displayAssertion(bundle: "com.example.Player", name: "Video Wake Lock")
        XCTAssertTrue(VideoDetector.detect(in: [unknownApp]).isEmpty)
        // Duplicate assertions produce one exception.
        XCTAssertEqual(VideoDetector.detect(in: [chromeVideo, chromeVideo]).count, 1)
    }

    @objc func testCallDetectorMatchesKnownAppsAndInputOnly() {
        XCTAssertEqual(CallDetector.matchingApp(for: "us.zoom.CptHost")?.name, "Zoom")
        XCTAssertEqual(CallDetector.matchingApp(for: "us.zoom.xpcservice")?.name, "Zoom")
        XCTAssertEqual(CallDetector.matchingApp(for: "com.tdesktop.Telegram")?.name, "Telegram")
        XCTAssertEqual(CallDetector.matchingApp(for: "com.tdesktop.Telegram.helper")?.name, "Telegram")
        XCTAssertEqual(CallDetector.matchingApp(for: "com.apple.FaceTime")?.name, "FaceTime")
        XCTAssertEqual(CallDetector.matchingApp(for: "com.apple.avconferenced")?.name, "FaceTime")
        XCTAssertEqual(CallDetector.matchingApp(for: "org.jitsi.meet")?.name, "Jitsi")
        XCTAssertEqual(CallDetector.matchingApp(for: "ru.yandex.desktop.telemost")?.name, "Яндекс Телемост")
        XCTAssertNil(CallDetector.matchingApp(for: "com.example.Unknown"))
        XCTAssertNil(CallDetector.matchingApp(for: ""))

        let input = audioProcess(bundle: "com.tdesktop.Telegram", input: true)
        let outputOnly = audioProcess(bundle: "com.tdesktop.Telegram", input: false, output: true)
        let detected = CallDetector.detect(in: [input, outputOnly])
        XCTAssertEqual(detected, [.call(appName: "Telegram", englishName: "Telegram")])

        // The two FaceTime helpers deduplicate into one exception.
        let faceTime = CallDetector.detect(in: [
            audioProcess(bundle: "com.apple.FaceTime", input: true),
            audioProcess(bundle: "com.apple.avconferenced", input: true),
        ])
        XCTAssertEqual(faceTime.count, 1)
        XCTAssertEqual(faceTime.first?.categoryTitle(using: Localization(language: .russian)), "Активный микрофон")

        let unknownInput = audioProcess(bundle: "com.example.Recorder", input: true)
        XCTAssertTrue(CallDetector.detect(in: [unknownInput]).isEmpty)

        let ru = Localization(language: .russian)
        let en = Localization(language: .english)
        let telemost = CallDetector.knownApps.first { $0.prefix == "ru.yandex.desktop.telemost" }
        XCTAssertEqual(telemost?.localizedName(using: ru), "Яндекс Телемост")
        XCTAssertEqual(telemost?.localizedName(using: en), "Yandex Telemost")
    }

    @objc func testScreenShareDetectorMatchesOnlyZoomCptHost() {
        XCTAssertEqual(
            ScreenShareDetector.detect(runningBundleIDs: ["us.zoom.CptHost"]),
            [.screenShare(appName: "Zoom", process: "CptHost")]
        )
        XCTAssertTrue(ScreenShareDetector.detect(runningBundleIDs: ["us.zoom.xos", "com.google.Chrome"]).isEmpty)
        XCTAssertTrue(ScreenShareDetector.detect(runningBundleIDs: []).isEmpty)
    }

    @objc func testExceptionDetectorCombinesInjectedObservations() {
        let power = [displayAssertion(bundle: "com.google.Chrome", name: "Video Wake Lock")]
        let audio = [audioProcess(bundle: "com.tdesktop.Telegram", input: true)]
        let apps = [
            RunningAppInfo(bundleIdentifier: "com.example.Work", name: "Work", isActive: true),
            RunningAppInfo(bundleIdentifier: "us.zoom.CptHost", name: "CptHost", isActive: false),
        ]
        let detector = ExceptionDetector(
            powerAssertions: { power },
            audioProcesses: { audio },
            runningApps: { apps }
        )
        var settings = Settings()
        settings.selectedApps = [
            SelectedAppRule(bundleIdentifier: "com.example.Work", name: "Work", mode: .active)
        ]
        let detected = detector.detect(settings: settings)
        XCTAssertEqual(detected.count, 4)
        XCTAssertTrue(detected.contains(.video(appName: "Google Chrome", assertion: "Video Wake Lock")))
        XCTAssertTrue(detected.contains(.call(appName: "Telegram", englishName: "Telegram")))
        XCTAssertTrue(detected.contains(.screenShare(appName: "Zoom", process: "CptHost")))
        XCTAssertTrue(detected.contains(.selectedApp(name: "Work", bundleID: "com.example.Work", mode: .active)))

        settings.videoExceptionEnabled = false
        settings.callExceptionEnabled = false
        settings.screenShareExceptionEnabled = false
        settings.selectedAppsExceptionEnabled = false
        XCTAssertTrue(detector.detect(settings: settings).isEmpty)

        // Disabled applications/screen-sharing must not even request the running-app list.
        final class Counter: @unchecked Sendable {
            var calls = 0
        }
        let counter = Counter()
        let isolated = ExceptionDetector(
            powerAssertions: { [] },
            audioProcesses: { [] },
            runningApps: {
                counter.calls += 1
                return []
            }
        )
        var offSettings = Settings()
        offSettings.selectedAppsExceptionEnabled = false
        offSettings.screenShareExceptionEnabled = false
        offSettings.videoExceptionEnabled = false
        offSettings.callExceptionEnabled = false
        XCTAssertTrue(isolated.detect(settings: offSettings).isEmpty)
        XCTAssertEqual(counter.calls, 0)
    }

    @objc func testDisplayIdentityRules() {
        let target = Fixtures.monitor
        // Same UUID with a new transient display ID is the same monitor.
        XCTAssertTrue(Fixtures.monitorNewID.isSameMonitor(as: target))
        // A known matching serial number identifies the monitor even if the UUID changed.
        var serialTarget = target
        serialTarget.serialNumber = 7
        var sameSerial = Fixtures.monitorNewID
        sameSerial.uuid = "OTHER-UUID"
        sameSerial.vendorID = target.vendorID
        sameSerial.modelID = target.modelID
        sameSerial.serialNumber = 7
        sameSerial.name = target.name
        XCTAssertTrue(sameSerial.isSameMonitor(as: serialTarget))
        // Different UUIDs with the same model and name but no serial are not trusted as the same monitor.
        var sameModelNoSerial = Fixtures.monitorNewID
        sameModelNoSerial.uuid = "OTHER-UUID"
        sameModelNoSerial.vendorID = target.vendorID
        sameModelNoSerial.modelID = target.modelID
        sameModelNoSerial.serialNumber = 0
        sameModelNoSerial.name = target.name
        XCTAssertFalse(sameModelNoSerial.isSameMonitor(as: target))
        // Different serial number is a different monitor even with the same model.
        var otherSerial = sameSerial
        otherSerial.serialNumber = 99
        otherSerial.name = ""
        XCTAssertFalse(otherSerial.isSameMonitor(as: serialTarget))
        // A different display that happens to reuse the transient ID is rejected because
        // the target has a stable identity (UUID/vendor/model).
        var reusedID = Fixtures.dummy
        reusedID.id = target.id
        reusedID.isVirtual = false
        reusedID.vendorID = 0x1234
        reusedID.modelID = 0x5678
        reusedID.uuid = "DIFFERENT"
        reusedID.name = "Other"
        XCTAssertFalse(reusedID.isSameMonitor(as: target))

        // Anonymous target without stable identity falls back to the transient ID only.
        let anonymous = DisplayDescriptor(id: 42, uuid: "", vendorID: 0, modelID: 0, serialNumber: 0, name: "")
        XCTAssertTrue(DisplayDescriptor(id: 42, name: "Other").isSameMonitor(as: anonymous))
        XCTAssertFalse(DisplayDescriptor(id: 43, name: "Other").isSameMonitor(as: anonymous))
        // Mixed stable/anonymous metadata must compare symmetrically: the transient ID is not
        // trusted when either descriptor has a stable identity.
        let anonymousSameID = DisplayDescriptor(id: target.id, uuid: "", vendorID: 0, modelID: 0, name: "")
        XCTAssertFalse(target.isSameMonitor(as: anonymousSameID))
        XCTAssertFalse(anonymousSameID.isSameMonitor(as: target))
        XCTAssertEqual(
            target.isSameMonitor(as: anonymousSameID),
            anonymousSameID.isSameMonitor(as: target)
        )
        XCTAssertEqual(
            target.isSameMonitor(as: Fixtures.monitorNewID),
            Fixtures.monitorNewID.isSameMonitor(as: target)
        )
        XCTAssertTrue(target.isSameMonitor(as: target))
        XCTAssertFalse(target.matchesIdentity(Fixtures.dummy))
    }
}
