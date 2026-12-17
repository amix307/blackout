import BlackoutCore
import BlackoutSystem
import Foundation

struct CommandExecution: Sendable {
    let outcome: CommandOutcome
    let snapshotAfter: DisplaySnapshot
    let finishedAt: Date
}

/// Executes one engine command against the display service and writes the technical command line
/// to the journal. It never mutates engine state; the coordinator records the result afterwards.
@MainActor
final class CommandExecutor {
    private let displayService: DisplayService
    private let logger: FileLogger

    init(displayService: DisplayService, logger: FileLogger) {
        self.displayService = displayService
        self.logger = logger
    }

    func execute(
        _ command: Command,
        source: String,
        beforeDisable: DisplayService.DisablePreparation? = nil
    ) async -> CommandExecution {
        let outcome: CommandOutcome
        let snapshotAfter: DisplaySnapshot

        switch command.action {
        case .off:
            if let target = command.target {
                let result = await displayService.disableAndConfirm(
                    target: target,
                    beforeDisable: beforeDisable
                )
                outcome = result.outcome
                snapshotAfter = result.snapshotAfter
            } else {
                outcome = .failed(CommandIssue.commandNoTarget)
                snapshotAfter = displayService.snapshot()
            }
        case .on:
            if let target = command.targetToEnable {
                let result = await displayService.enableAndConfirm(target: target)
                outcome = result.outcome
                snapshotAfter = result.snapshotAfter
            } else {
                outcome = .failed(CommandIssue.commandNoEnableTarget)
                snapshotAfter = displayService.snapshot()
            }
        }

        let finishedAt = Date()
        let targetID: UInt32? = command.action == .off ? command.target?.id : command.targetToEnable?.id
        let activeAfter = snapshotAfter.active.map { "\($0.id):\($0.technicalName)" }
        let elapsed = String(format: "%.2f", finishedAt.timeIntervalSince(command.issuedAt))
        logger.log(
            "CMD action=\(command.action.rawValue) reason=\(command.reason.rawValue) "
                + "target=\(String(describing: targetID)) source=\(source) outcome=\(Self.outcomeLog(outcome)) "
                + "elapsed=\(elapsed)s activeAfter=\(activeAfter)"
        )
        return CommandExecution(outcome: outcome, snapshotAfter: snapshotAfter, finishedAt: finishedAt)
    }

    private static func outcomeLog(_ outcome: CommandOutcome) -> String {
        switch outcome {
        case .confirmed:
            return "confirmed"
        case .sentUnconfirmed(let why):
            return "sentUnconfirmed(\(why))"
        case .failed(let why):
            return "failed(\(why))"
        }
    }
}
