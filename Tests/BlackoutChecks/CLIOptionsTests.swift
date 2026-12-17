import BlackoutCore
import Foundation

final class CLIOptionsTests: TestCase {
    @objc func testDefaultAndSimpleCommands() {
        XCTAssertEqual(CLIOptions.parse([]), .success(.help))
        XCTAssertEqual(CLIOptions.parse(["help"]), .success(.help))
        XCTAssertEqual(CLIOptions.parse(["--help"]), .success(.help))
        XCTAssertEqual(CLIOptions.parse(["-h"]), .success(.help))
        XCTAssertEqual(CLIOptions.parse(["status"]), .success(.status))
        XCTAssertEqual(CLIOptions.parse(["probe"]), .success(.probe))
        XCTAssertEqual(CLIOptions.parse(["list"]), .success(.list))
        XCTAssertEqual(CLIOptions.parse(["on"]), .success(.on))
        XCTAssertEqual(CLIOptions.parse(["test-cycle"]), .success(.testCycle(offSeconds: 4)))
        XCTAssertEqual(CLIOptions.parse(["off"]), .success(.off(hold: false, autoSeconds: 6)))
    }

    @objc func testOptionsAreParsedStrictly() {
        XCTAssertEqual(CLIOptions.parse(["test-cycle", "--off-seconds", "2.5"]), .success(.testCycle(offSeconds: 2.5)))
        XCTAssertEqual(CLIOptions.parse(["off", "--hold"]), .success(.off(hold: true, autoSeconds: 6)))
        XCTAssertEqual(CLIOptions.parse(["off", "--seconds", "10"]), .success(.off(hold: false, autoSeconds: 10)))
        XCTAssertEqual(
            CLIOptions.parse(["off", "--hold", "--seconds", "3"]),
            .success(.off(hold: true, autoSeconds: 3))
        )
    }

    @objc func testInvalidArgumentsReturnSpecificErrors() {
        XCTAssertEqual(CLIOptions.parse(["pause"]), .failure(.unknownCommand("pause")))
        XCTAssertEqual(CLIOptions.parse(["status", "extra"]), .failure(.unknownOption("extra")))
        XCTAssertEqual(CLIOptions.parse(["help", "--verbose"]), .failure(.unknownOption("--verbose")))
        XCTAssertEqual(CLIOptions.parse(["test-cycle", "--off-seconds"]), .failure(.missingValue("--off-seconds")))
        XCTAssertEqual(
            CLIOptions.parse(["test-cycle", "--off-seconds", "abc"]),
            .failure(.invalidNumber(option: "--off-seconds", value: "abc"))
        )
        XCTAssertEqual(
            CLIOptions.parse(["test-cycle", "--off-seconds", "0.5"]),
            .failure(.outOfRange(option: "--off-seconds", minimum: 1))
        )
        XCTAssertEqual(CLIOptions.parse(["test-cycle", "--seconds", "2"]), .failure(.unknownOption("--seconds")))
        XCTAssertEqual(CLIOptions.parse(["off", "--unknown"]), .failure(.unknownOption("--unknown")))
        XCTAssertEqual(CLIOptions.parse(["off", "--seconds"]), .failure(.missingValue("--seconds")))
        XCTAssertEqual(
            CLIOptions.parse(["off", "--seconds", "nan"]),
            .failure(.invalidNumber(option: "--seconds", value: "nan"))
        )
        XCTAssertEqual(
            CLIOptions.parse(["off", "--seconds", "-5"]),
            .failure(.outOfRange(option: "--seconds", minimum: 1))
        )
        XCTAssertEqual(
            CLIOptions.parse(["test-cycle", "--off-seconds", "1e30"]),
            .failure(.exceedsMaximum(option: "--off-seconds", maximum: 86_400))
        )
        XCTAssertEqual(
            CLIOptions.parse(["off", "--seconds", "86401"]),
            .failure(.exceedsMaximum(option: "--seconds", maximum: 86_400))
        )
    }
}
