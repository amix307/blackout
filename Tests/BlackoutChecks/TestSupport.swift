import BlackoutCore
import Foundation
import ObjectiveC.runtime

final class CalendarBox: @unchecked Sendable {
    var calendar: Calendar
    init(_ calendar: Calendar) { self.calendar = calendar }
}

func makeCalendar(_ timeZoneID: String = "Europe/Moscow") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: timeZoneID)!
    calendar.locale = Locale(identifier: "en_US_POSIX")
    return calendar
}

func makeDate(
    _ year: Int, _ month: Int, _ day: Int,
    _ hour: Int, _ minute: Int, _ second: Int = 0,
    timeZoneID: String = "Europe/Moscow"
) -> Date {
    let calendar = makeCalendar(timeZoneID)
    var comps = DateComponents()
    comps.year = year
    comps.month = month
    comps.day = day
    comps.hour = hour
    comps.minute = minute
    comps.second = second
    return calendar.date(from: comps)!
}

enum Fixtures {
    static let monitor = DisplayDescriptor(
        id: 3,
        uuid: "E73CEBFA-CB03-4F69-BD67-0A98BFFF407B",
        vendorID: 0x506c,
        modelID: 0x3401,
        serialNumber: 0,
        name: "34R83Q",
        isBuiltin: false,
        isVirtual: false,
        isMain: true,
        width: 3440,
        height: 1440
    )

    static let monitorNewID = DisplayDescriptor(
        id: 9,
        uuid: "E73CEBFA-CB03-4F69-BD67-0A98BFFF407B",
        vendorID: 0x506c,
        modelID: 0x3401,
        serialNumber: 0,
        name: "34R83Q",
        isBuiltin: false,
        isVirtual: false,
        isMain: true,
        width: 3440,
        height: 1440
    )

    static let dummy = DisplayDescriptor(
        id: 16,
        uuid: "CEC19168-CD54-4C01-8B9B-232E436BFCE2",
        vendorID: 0x756e_6b6e,
        modelID: 0x7669_7274,
        serialNumber: 0,
        name: "",
        isBuiltin: false,
        isVirtual: true,
        isMain: true,
        width: 1920,
        height: 1080
    )

    static let builtin = DisplayDescriptor(
        id: 1,
        uuid: "BUILTIN-0001",
        vendorID: 0x610,
        modelID: 0x1,
        serialNumber: 0,
        name: "Built-in Retina Display",
        isBuiltin: true,
        isMain: false,
        width: 3024,
        height: 1964
    )

    static let active = DisplaySnapshot(active: [monitor], online: [monitor])
    static let activeWithDummy = DisplaySnapshot(active: [monitor], online: [dummy, monitor])
    static let off = DisplaySnapshot(active: [dummy], online: [dummy])
    static let activeNewID = DisplaySnapshot(active: [monitorNewID], online: [monitorNewID])
    static let empty = DisplaySnapshot()
}

/// Test harness for continuous polling with a controllable clock, display list and activity.
final class Harness {
    let calendarBox: CalendarBox
    var engine: RulesEngine
    var now: Date
    var snapshot: DisplaySnapshot
    var lastInputAt: Date?
    var lastKeyAt: Date?
    var lastMouseAt: Date?
    var rawExceptions: [IdleException] = []

    init(
        settings: Settings,
        start: Date,
        snapshot: DisplaySnapshot = Fixtures.active,
        lastInputAt: Date? = nil,
        calendar: Calendar = makeCalendar(),
        persisted: PersistedEngineState = PersistedEngineState(),
        maximumPollGap: TimeInterval = 5.0
    ) {
        self.calendarBox = CalendarBox(calendar)
        self.now = start
        self.snapshot = snapshot
        self.lastInputAt = lastInputAt ?? start
        let config = EngineConfiguration(
            calendarProvider: { [calendarBox] in calendarBox.calendar }, maximumPollGap: maximumPollGap)
        self.engine = RulesEngine(settings: settings, persisted: persisted, now: start, configuration: config)
    }

    /// Moves time forward by `delta` seconds in one evaluation step.
    @discardableResult
    func tick(by delta: TimeInterval = 1) -> [Command] {
        now = now.addingTimeInterval(delta)
        let commands = engine.tick(
            now: now,
            snapshot: snapshot,
            activity: ActivitySnapshot(lastInputAt: lastInputAt, lastKeyAt: lastKeyAt, lastMouseAt: lastMouseAt),
            rawExceptions: rawExceptions
        )
        return commands
    }

    /// Runs many consecutive evaluation steps, collecting every command.
    @discardableResult
    func run(seconds: TimeInterval, step: TimeInterval = 1) -> [Command] {
        var commands: [Command] = []
        var remaining = seconds
        while remaining > 0.000_001 {
            let delta = min(step, remaining)
            commands.append(contentsOf: tick(by: delta))
            remaining -= delta
        }
        return commands
    }

    /// Runs consecutive polls until `date` (exclusive of overshooting it).
    @discardableResult
    func run(until date: Date, step: TimeInterval = 1) -> [Command] {
        var commands: [Command] = []
        while now.addingTimeInterval(step) <= date.addingTimeInterval(0.000_001) {
            commands.append(contentsOf: tick(by: step))
        }
        let leftover = date.timeIntervalSince(now)
        if leftover > 0.000_001 {
            commands.append(contentsOf: tick(by: leftover))
        }
        return commands
    }

    /// Reports the command result and updates the fake display snapshot accordingly when confirmed.
    func apply(
        _ command: Command,
        outcome: CommandOutcome = .confirmed,
        finishedAt: Date? = nil
    ) {
        if case .confirmed = outcome {
            switch command.action {
            case .off:
                snapshot = Fixtures.off
            case .on:
                snapshot =
                    command.targetToEnable?.id == Fixtures.monitorNewID.id
                    ? Fixtures.activeNewID
                    : Fixtures.active
            }
        }
        engine.recordResult(
            for: command,
            outcome: outcome,
            finishedAt: finishedAt ?? now,
            snapshotAfter: snapshot
        )
    }

    func performManualOff(outcome: CommandOutcome = .confirmed) -> Command? {
        let result = engine.manualOff(now: now, snapshot: snapshot)
        guard case .command(let command) = result else { return nil }
        apply(command, outcome: outcome)
        return command
    }

    func performManualOn(outcome: CommandOutcome = .confirmed) -> Command? {
        let result = engine.manualOn(now: now, snapshot: snapshot)
        guard case .command(let command) = result else { return nil }
        apply(command, outcome: outcome)
        return command
    }

    /// Simulates the monitor being switched on outside the app (physical button / cable).
    func externalPowerOn(snapshot newSnapshot: DisplaySnapshot = Fixtures.active) {
        snapshot = newSnapshot
    }
}

func baseSettings() -> Settings {
    var s = Settings()
    s.idleEnabled = false
    s.nightIdleEnabled = false
    s.scheduleEnabled = false
    s.autoWakeMode = .off
    return s
}

// MARK: - Minimal self-contained test runner (works with Command Line Tools only)

struct TestFailure {
    let file: String
    let line: UInt
    let message: String
}

final class TestReporter: @unchecked Sendable {
    static let shared = TestReporter()
    var failures: [TestFailure] = []
    var currentTest = ""
    var assertions = 0

    func record(_ message: String, file: StaticString, line: UInt) {
        failures.append(TestFailure(file: "\(file)", line: line, message: message))
    }
}

func XCTFail(_ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    TestReporter.shared.record(message.isEmpty ? "XCTFail" : message, file: file, line: line)
}

func XCTAssertTrue(
    _ expression: @autoclosure () -> Bool,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    TestReporter.shared.assertions += 1
    if !expression() {
        TestReporter.shared.record(
            "XCTAssertTrue failed" + (message.isEmpty ? "" : " — \(message)"), file: file, line: line)
    }
}

func XCTAssertFalse(
    _ expression: @autoclosure () -> Bool,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    TestReporter.shared.assertions += 1
    if expression() {
        TestReporter.shared.record(
            "XCTAssertFalse failed" + (message.isEmpty ? "" : " — \(message)"), file: file, line: line)
    }
}

func XCTAssertEqual<T: Equatable>(
    _ expression1: @autoclosure () -> T,
    _ expression2: @autoclosure () -> T,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    TestReporter.shared.assertions += 1
    let a = expression1()
    let b = expression2()
    if a != b {
        TestReporter.shared.record(
            "XCTAssertEqual failed: \"\(a)\" is not equal to \"\(b)\"" + (message.isEmpty ? "" : " — \(message)"),
            file: file, line: line
        )
    }
}

func XCTAssertEqual(
    _ expression1: @autoclosure () -> Double,
    _ expression2: @autoclosure () -> Double,
    accuracy: Double,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    TestReporter.shared.assertions += 1
    let a = expression1()
    let b = expression2()
    if a.isNaN || b.isNaN || abs(a - b) > accuracy {
        TestReporter.shared.record(
            "XCTAssertEqual failed: \"\(a)\" is not equal to \"\(b)\" with accuracy \(accuracy)"
                + (message.isEmpty ? "" : " — \(message)"),
            file: file, line: line
        )
    }
}

func XCTAssertLessThanOrEqual<T: Comparable>(
    _ expression1: @autoclosure () -> T,
    _ expression2: @autoclosure () -> T,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    TestReporter.shared.assertions += 1
    let a = expression1()
    let b = expression2()
    if !(a <= b) {
        TestReporter.shared.record(
            "XCTAssertLessThanOrEqual failed: \"\(a)\" is not <= \"\(b)\""
                + (message.isEmpty ? "" : " — \(message)"),
            file: file, line: line
        )
    }
}

func XCTAssertGreaterThan<T: Comparable>(
    _ expression1: @autoclosure () -> T,
    _ expression2: @autoclosure () -> T,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    TestReporter.shared.assertions += 1
    let a = expression1()
    let b = expression2()
    if !(a > b) {
        TestReporter.shared.record(
            "XCTAssertGreaterThan failed: \"\(a)\" is not > \"\(b)\""
                + (message.isEmpty ? "" : " — \(message)"),
            file: file, line: line
        )
    }
}

func XCTAssertNotEqual<T: Equatable>(
    _ expression1: @autoclosure () -> T,
    _ expression2: @autoclosure () -> T,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    TestReporter.shared.assertions += 1
    let a = expression1()
    let b = expression2()
    if a == b {
        TestReporter.shared.record(
            "XCTAssertNotEqual failed: \"\(a)\" is equal to \"\(b)\""
                + (message.isEmpty ? "" : " — \(message)"),
            file: file, line: line
        )
    }
}

func XCTAssertNil<T>(
    _ expression: @autoclosure () -> T?,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    TestReporter.shared.assertions += 1
    if let value = expression() {
        TestReporter.shared.record(
            "XCTAssertNil failed: got \"\(value)\"" + (message.isEmpty ? "" : " — \(message)"),
            file: file, line: line
        )
    }
}

func XCTAssertNotNil<T>(
    _ expression: @autoclosure () -> T?,
    _ message: String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) {
    TestReporter.shared.assertions += 1
    if expression() == nil {
        TestReporter.shared.record(
            "XCTAssertNotNil failed" + (message.isEmpty ? "" : " — \(message)"),
            file: file, line: line
        )
    }
}

class TestCase: NSObject {
    required override init() {
        super.init()
    }
}

enum SelfContainedTestRunner {
    static func runAll() -> Int32 {
        let reporter = TestReporter.shared
        let count = objc_getClassList(nil, 0)
        guard count > 0 else {
            print("Unable to enumerate test classes")
            return 1
        }
        let buffer = UnsafeMutablePointer<AnyClass?>.allocate(capacity: Int(count))
        defer { buffer.deallocate() }
        let actual = objc_getClassList(AutoreleasingUnsafeMutablePointer(buffer), count)

        var classes: [AnyClass] = []
        for index in 0..<Int(actual) {
            guard let cls = buffer[index] else { continue }
            if class_getSuperclass(cls) == TestCase.self {
                classes.append(cls)
            }
        }
        classes.sort { String(describing: $0) < String(describing: $1) }

        var totalTests = 0
        var failedTests = 0
        for cls in classes {
            guard let testClass = cls as? TestCase.Type else { continue }
            var methodCount: UInt32 = 0
            guard let methods = class_copyMethodList(cls, &methodCount) else { continue }
            var selectors: [Selector] = []
            for index in 0..<Int(methodCount) {
                let selector = method_getName(methods[index])
                if NSStringFromSelector(selector).hasPrefix("test") {
                    selectors.append(selector)
                }
            }
            free(methods)
            selectors.sort { NSStringFromSelector($0) < NSStringFromSelector($1) }
            let className = String(describing: cls)
            for selector in selectors {
                totalTests += 1
                let testName = "\(className).\(NSStringFromSelector(selector))"
                reporter.currentTest = testName
                print("RUN   \(testName)")
                let before = reporter.failures.count
                let instance = testClass.init()
                _ = instance.perform(selector)
                let newFailures = reporter.failures.count - before
                if newFailures == 0 {
                    print("PASS  \(testName)")
                } else {
                    failedTests += 1
                    print("FAIL  \(testName) (\(newFailures) assertion failure(s))")
                }
            }
        }

        print("")
        print("Executed \(totalTests) tests, \(reporter.assertions) assertions, \(failedTests) failed tests.")
        if !reporter.failures.isEmpty {
            print("")
            for failure in reporter.failures {
                print("\(failure.file):\(failure.line): \(failure.message)")
            }
        }
        return failedTests == 0 && totalTests > 0 ? 0 : 1
    }
}
