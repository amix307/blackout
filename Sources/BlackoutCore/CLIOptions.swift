import Foundation

public enum CLICommand: Equatable, Sendable {
    case help
    case status
    case probe
    case list
    case testCycle(offSeconds: Double)
    case off(hold: Bool, autoSeconds: Double)
    case on
}

public enum CLIArgumentError: Error, Equatable, Sendable {
    case unknownCommand(String)
    case unknownOption(String)
    case missingValue(String)
    case invalidNumber(option: String, value: String)
    case outOfRange(option: String, minimum: Double)
    case exceedsMaximum(option: String, maximum: Double)
}

/// Strict, testable parser for `blackoutctl` arguments.
public enum CLIOptions {
    public static func parse(_ arguments: [String]) -> Result<CLICommand, CLIArgumentError> {
        guard let first = arguments.first else { return .success(.help) }
        let rest = Array(arguments.dropFirst())

        switch first {
        case "help", "--help", "-h":
            if let extra = rest.first { return .failure(.unknownOption(extra)) }
            return .success(.help)
        case "status":
            return noOptions(rest, command: .status)
        case "probe":
            return noOptions(rest, command: .probe)
        case "list":
            return noOptions(rest, command: .list)
        case "on":
            return noOptions(rest, command: .on)
        case "test-cycle":
            return parseTestCycle(rest)
        case "off":
            return parseOff(rest)
        default:
            return .failure(.unknownCommand(first))
        }
    }

    private static let defaultOffSeconds: Double = 4
    private static let defaultAutoSeconds: Double = 6
    private static let maximumSeconds: Double = 86_400

    private static func noOptions(_ rest: [String], command: CLICommand) -> Result<CLICommand, CLIArgumentError> {
        if let extra = rest.first { return .failure(.unknownOption(extra)) }
        return .success(command)
    }

    private static func parseTestCycle(_ rest: [String]) -> Result<CLICommand, CLIArgumentError> {
        var offSeconds = defaultOffSeconds
        var index = 0
        while index < rest.count {
            let argument = rest[index]
            guard argument == "--off-seconds" else { return .failure(.unknownOption(argument)) }
            guard index + 1 < rest.count else { return .failure(.missingValue(argument)) }
            let value = rest[index + 1]
            guard let parsed = Double(value), parsed.isFinite else {
                return .failure(.invalidNumber(option: argument, value: value))
            }
            guard parsed >= 1 else { return .failure(.outOfRange(option: argument, minimum: 1)) }
            guard parsed <= maximumSeconds else {
                return .failure(.exceedsMaximum(option: argument, maximum: maximumSeconds))
            }
            offSeconds = parsed
            index += 2
        }
        return .success(.testCycle(offSeconds: offSeconds))
    }

    private static func parseOff(_ rest: [String]) -> Result<CLICommand, CLIArgumentError> {
        var hold = false
        var autoSeconds = defaultAutoSeconds
        var index = 0
        while index < rest.count {
            let argument = rest[index]
            switch argument {
            case "--hold":
                hold = true
                index += 1
            case "--seconds":
                guard index + 1 < rest.count else { return .failure(.missingValue(argument)) }
                let value = rest[index + 1]
                guard let parsed = Double(value), parsed.isFinite else {
                    return .failure(.invalidNumber(option: argument, value: value))
                }
                guard parsed >= 1 else { return .failure(.outOfRange(option: argument, minimum: 1)) }
                guard parsed <= maximumSeconds else {
                    return .failure(.exceedsMaximum(option: argument, maximum: maximumSeconds))
                }
                autoSeconds = parsed
                index += 2
            default:
                return .failure(.unknownOption(argument))
            }
        }
        return .success(.off(hold: hold, autoSeconds: autoSeconds))
    }
}
