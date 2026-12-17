import BlackoutCore
import Foundation

/// Pure formatting of menu/status text from engine state. Kept separate from `AppController`
/// so status wording can be reviewed and tested in isolation.
public struct StatusTextFormatter {
    public let localization: Localization

    public init(localization: Localization) {
        self.localization = localization
    }

    public func monitorStatusLine(_ state: MonitorState) -> String {
        switch state {
        case .active(let display):
            return localization.statusActive(displayName: display.displayName(using: localization))
        case .softwareOff:
            return localization.statusSoftwareOff
        case .unknown:
            return localization.statusUnknown
        case .ambiguous(let count):
            return localization.statusAmbiguous(count: count)
        }
    }

    public func lastCommandLine(_ command: CommandRecord?) -> String {
        guard let command else { return localization.lastCommandNone }
        return localization.lastCommand(
            verb: command.action.verb(using: localization),
            displayName: command.displayName,
            time: DateFormats.time(command.startedAt, localization: localization),
            outcome: command.outcome.title(using: localization)
        )
    }

    public func pauseLine(_ status: PauseStatus) -> String? {
        switch status {
        case .none:
            return nil
        case .until(let date):
            return localization.pauseUntil(time: DateFormats.time(date, localization: localization))
        case .indefinite:
            return localization.pauseIndefinite
        }
    }

    public func nextScheduleDescription(settings: Settings, engine: RulesEngine, at now: Date) -> String? {
        guard settings.scheduleEnabled, let next = engine.nextScheduleOccurrence(after: now) else { return nil }
        return DateFormats.relative(next, now: now, localization: localization)
    }

    public func automationLines(settings: Settings, engine: RulesEngine, at now: Date) -> [String] {
        var lines: [String] = []
        let nextSchedule = settings.scheduleEnabled ? engine.nextScheduleOccurrence(after: now) : nil

        if let nextSchedule {
            let relative = DateFormats.relative(nextSchedule, now: now, localization: localization)
            lines.append(localization.nextStrictSchedule(relative: relative))
        }

        if settings.idleEnabled || settings.nightIdleEnabled {
            if engine.monitorState.isActive {
                if !engine.activeExceptions.isEmpty {
                    lines.append(localization.nextIdleAfterException)
                } else if engine.idleCycleCompleted {
                    lines.append(localization.nextIdleAfterInput)
                } else if let remaining = engine.idleRemaining(at: now),
                    let timeout = engine.applicableTimeout,
                    let rule = engine.applicableIdleRule
                {
                    lines.append(
                        localization.nextIdle(
                            isNight: rule == .night,
                            timeoutMinutes: Int(timeout / 60),
                            wait: DateFormats.duration(remaining, localization: localization)
                        ))
                } else if engine.applicableTimeout == nil, !engine.inNightWindow {
                    lines.append(localization.nextNightIdleOutsideWindow)
                }
            }
        }

        if settings.scheduleEnabled, nextSchedule == nil {
            lines.append(localization.scheduleCannotFire)
        } else if lines.isEmpty {
            lines.append(localization.automationOff)
        }
        return lines
    }
}
