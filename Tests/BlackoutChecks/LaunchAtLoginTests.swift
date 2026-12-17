import BlackoutCore
import BlackoutSystem
import Dispatch
import Foundation

private final class RunnerRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [(String, [String])] = []
    private var status: Int32

    init(status: Int32 = 0) {
        self.status = status
    }

    func setStatus(_ newStatus: Int32) {
        lock.lock()
        status = newStatus
        lock.unlock()
    }

    var calls: [(executable: String, arguments: [String])] {
        lock.lock()
        defer { lock.unlock() }
        return storage.map { ($0.0, $0.1) }
    }

    func record(_ executable: String, _ arguments: [String]) -> Int32 {
        lock.lock()
        storage.append((executable, arguments))
        let result = status
        lock.unlock()
        return result
    }

    var runner: ProcessRunner {
        { [self] executable, arguments in
            record(executable, arguments)
        }
    }
}

private final class AsyncResultBox: @unchecked Sendable {
    var result: Result<Void, Error>?
    var boolResult: Result<Bool, Error>?
}

private final class BoolFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool?

    func set(_ value: Bool) {
        lock.lock()
        stored = value
        lock.unlock()
    }

    var value: Bool? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

final class LaunchAtLoginTests: TestCase {
    private func runAsync(_ operation: @escaping @Sendable () async -> Void) {
        let semaphore = DispatchSemaphore(value: 0)
        Task {
            await operation()
            semaphore.signal()
        }
        while semaphore.wait(timeout: .now()) == .timedOut {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private func makeDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("blackout-launch-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func plist(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
    }

    @objc func testEnableWritesValidAgentPlistAndDisableRemovesIt() {
        let dir = makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let recorder = RunnerRecorder()
        let executable = "/Applications/Blackout.app/Contents/MacOS/Blackout"
        let manager = LaunchAtLoginManager(
            launchAgentsDirectory: dir,
            executablePath: executable,
            runner: recorder.runner
        )
        XCTAssertFalse(manager.isEnabled)
        XCTAssertNil(manager.configuredExecutablePath)

        let enableBox = AsyncResultBox()
        runAsync {
            do {
                try await manager.setEnabled(true)
                enableBox.result = .success(())
            } catch {
                enableBox.result = .failure(error)
            }
        }
        if case .failure(let error) = enableBox.result {
            XCTFail("enable failed: \(error)")
        }
        XCTAssertTrue(manager.isEnabled)
        XCTAssertEqual(manager.configuredExecutablePath, executable)
        let contents = plist(at: manager.plistURL)
        XCTAssertEqual(contents?["Label"] as? String, "local.monitorblackout.loginitem")
        XCTAssertEqual(contents?["ProgramArguments"] as? [String], [executable])
        XCTAssertEqual(contents?["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(contents?["KeepAlive"] as? Bool, false)
        XCTAssertEqual(contents?["LimitLoadToSessionType"] as? String, "Aqua")
        XCTAssertTrue(recorder.calls.isEmpty, "enabling must not run launchctl")

        recorder.setStatus(0)
        let disableBox = AsyncResultBox()
        runAsync {
            do {
                try await manager.setEnabled(false)
                disableBox.result = .success(())
            } catch {
                disableBox.result = .failure(error)
            }
        }
        if case .failure(let error) = disableBox.result {
            XCTFail("disable failed: \(error)")
        }
        XCTAssertFalse(manager.isEnabled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: manager.plistURL.path))
        XCTAssertEqual(recorder.calls.count, 1)
        XCTAssertEqual(recorder.calls.first?.executable, "/bin/launchctl")
        XCTAssertEqual(recorder.calls.first?.arguments, ["bootout", "gui/\(getuid())/local.monitorblackout.loginitem"])
    }

    @objc func testDisableAcceptsNotLoadedStatusAndReportsRealFailure() {
        let dir = makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let recorder = RunnerRecorder()
        let manager = LaunchAtLoginManager(
            launchAgentsDirectory: dir, executablePath: "/tmp/Blackout", runner: recorder.runner)

        let enableBox = AsyncResultBox()
        runAsync {
            do {
                try await manager.setEnabled(true)
                enableBox.result = .success(())
            } catch {
                enableBox.result = .failure(error)
            }
        }
        XCTAssertTrue(manager.isEnabled)

        // launchctl returns 3 when the job is not loaded: removing the plist still succeeds.
        recorder.setStatus(3)
        let notLoadedBox = AsyncResultBox()
        runAsync {
            do {
                try await manager.setEnabled(false)
                notLoadedBox.result = .success(())
            } catch {
                notLoadedBox.result = .failure(error)
            }
        }
        if case .failure(let error) = notLoadedBox.result {
            XCTFail("bootout status 3 should be accepted: \(error)")
        }
        XCTAssertFalse(manager.isEnabled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: manager.plistURL.path))

        // A real launchctl failure is surfaced and leaves the plist in place.
        let enableAgain = AsyncResultBox()
        runAsync {
            do {
                try await manager.setEnabled(true)
                enableAgain.result = .success(())
            } catch {
                enableAgain.result = .failure(error)
            }
        }
        recorder.setStatus(1)
        let failBox = AsyncResultBox()
        runAsync {
            do {
                try await manager.setEnabled(false)
                failBox.result = .success(())
            } catch {
                failBox.result = .failure(error)
            }
        }
        guard case .failure(let error) = failBox.result else {
            XCTFail("disable should throw when launchctl fails")
            return
        }
        XCTAssertEqual(error as? LaunchAtLoginError, .bootoutFailed(status: 1))
        XCTAssertTrue(FileManager.default.fileExists(atPath: manager.plistURL.path))
    }

    @objc func testDisableRemovesPlistBeforeBootout() {
        let dir = makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let plistURL = dir.appendingPathComponent("local.monitorblackout.loginitem.plist")
        let presentDuringBootout = BoolFlag()
        let manager = LaunchAtLoginManager(
            launchAgentsDirectory: dir,
            executablePath: "/tmp/Blackout",
            runner: { _, arguments in
                if arguments.first == "bootout" {
                    presentDuringBootout.set(FileManager.default.fileExists(atPath: plistURL.path))
                }
                return 0
            }
        )
        let enableBox = AsyncResultBox()
        runAsync {
            do {
                try await manager.setEnabled(true)
                enableBox.result = .success(())
            } catch {
                enableBox.result = .failure(error)
            }
        }
        if case .failure(let error) = enableBox.result { XCTFail("enable failed: \(error)") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: plistURL.path))

        let disableBox = AsyncResultBox()
        runAsync {
            do {
                try await manager.setEnabled(false)
                disableBox.result = .success(())
            } catch {
                disableBox.result = .failure(error)
            }
        }
        if case .failure(let error) = disableBox.result { XCTFail("disable failed: \(error)") }
        XCTAssertEqual(presentDuringBootout.value, false, "plist must be removed before launchctl bootout")
        XCTAssertFalse(manager.isEnabled)
    }

    @objc func testRefreshPathUpdatesMovedApplicationAndIsIdempotent() {
        let dir = makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let recorder = RunnerRecorder()
        let oldPath = "/Volumes/Old/Blackout.app/Contents/MacOS/Blackout"
        let newPath = "/Applications/Blackout.app/Contents/MacOS/Blackout"
        let first = LaunchAtLoginManager(launchAgentsDirectory: dir, executablePath: oldPath, runner: recorder.runner)
        let enableBox = AsyncResultBox()
        runAsync {
            do {
                try await first.setEnabled(true)
                enableBox.result = .success(())
            } catch {
                enableBox.result = .failure(error)
            }
        }
        XCTAssertEqual(first.configuredExecutablePath, oldPath)

        let moved = LaunchAtLoginManager(launchAgentsDirectory: dir, executablePath: newPath, runner: recorder.runner)
        XCTAssertEqual(moved.configuredExecutablePath, oldPath)
        let refreshBox = AsyncResultBox()
        runAsync {
            do {
                refreshBox.boolResult = .success(try await moved.refreshPathIfNeeded())
            } catch {
                refreshBox.boolResult = .failure(error)
            }
        }
        XCTAssertEqual(try? refreshBox.boolResult?.get(), true)
        XCTAssertEqual(moved.configuredExecutablePath, newPath)

        let secondRefreshBox = AsyncResultBox()
        runAsync {
            do {
                secondRefreshBox.boolResult = .success(try await moved.refreshPathIfNeeded())
            } catch {
                secondRefreshBox.boolResult = .failure(error)
            }
        }
        XCTAssertEqual(try? secondRefreshBox.boolResult?.get(), false)

        // A disabled agent is not touched by a path refresh.
        let disabledBox = AsyncResultBox()
        runAsync {
            do {
                try await moved.setEnabled(false)
                disabledBox.result = .success(())
            } catch {
                disabledBox.result = .failure(error)
            }
        }
        let other = LaunchAtLoginManager(
            launchAgentsDirectory: dir, executablePath: "/Somewhere/Else/Blackout", runner: recorder.runner)
        let noRefreshBox = AsyncResultBox()
        runAsync {
            do {
                noRefreshBox.boolResult = .success(try await other.refreshPathIfNeeded())
            } catch {
                noRefreshBox.boolResult = .failure(error)
            }
        }
        XCTAssertEqual(try? noRefreshBox.boolResult?.get(), false)
    }

    @objc func testInvalidPlistIsNotConsideredEnabled() {
        let dir = makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let manager = LaunchAtLoginManager(
            launchAgentsDirectory: dir, executablePath: "/tmp/Blackout", runner: RunnerRecorder().runner)

        let wrongLabel: [String: Any] = ["Label": "com.example.other", "ProgramArguments": ["/tmp/Blackout"]]
        let wrongLabelData = try! PropertyListSerialization.data(fromPropertyList: wrongLabel, format: .xml, options: 0)
        try! wrongLabelData.write(to: manager.plistURL)
        XCTAssertFalse(manager.isEnabled)
        XCTAssertNil(manager.configuredExecutablePath)

        let missingArguments: [String: Any] = ["Label": "local.monitorblackout.loginitem"]
        let missingData = try! PropertyListSerialization.data(
            fromPropertyList: missingArguments, format: .xml, options: 0)
        try! missingData.write(to: manager.plistURL)
        XCTAssertFalse(manager.isEnabled)

        try! Data("not a plist".utf8).write(to: manager.plistURL)
        XCTAssertFalse(manager.isEnabled)
    }
}
