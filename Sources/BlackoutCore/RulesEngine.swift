import Foundation

public struct EngineConfiguration: Sendable {
    /// Calendar/time zone used for wall-clock rules. Defaults to the live system calendar.
    public var calendarProvider: @Sendable () -> Calendar
    /// A gap between polls larger than this is treated as sleep, a clock jump, or another discontinuity.
    public var maximumPollGap: TimeInterval

    public init(
        calendarProvider: @escaping @Sendable () -> Calendar = { Calendar.autoupdatingCurrent },
        maximumPollGap: TimeInterval = 5.0
    ) {
        self.calendarProvider = calendarProvider
        self.maximumPollGap = maximumPollGap
    }
}

public enum IdleRuleKind: String, Equatable, Sendable {
    case day
    case night
}

public enum ManualCommandResult: Equatable, Sendable {
    case command(Command)
    case noTarget
    case alreadyActive
    case ambiguous(count: Int)
    case observationUnavailable
    case recoveryPending
}

/// Pure rules engine. It never talks to displays, timers, or macOS directly:
/// callers supply `now`, a display snapshot, activity timestamps and detected exceptions,
/// then execute returned commands and report the observed result back via `recordResult`.
///
/// It is a value type: all state transitions are explicit `mutating` methods, so there is no
/// shared mutable state between tests, the UI, or the persisted store.
public struct RulesEngine: Sendable {
    public private(set) var settings: Settings
    public private(set) var persisted: PersistedEngineState
    public let configuration: EngineConfiguration

    // Observed / derived state (safe to read from the UI)
    public private(set) var monitorState: MonitorState = .unknown
    public private(set) var activeExceptions: [IdleException] = []
    public private(set) var effectiveIdle: TimeInterval = 0
    public private(set) var applicableTimeout: TimeInterval?
    public private(set) var applicableIdleRule: IdleRuleKind?
    public private(set) var inNightWindow = false
    public private(set) var idleCycleCompleted = false
    public private(set) var autoWakeEligible = false
    public private(set) var autoWakeConsumed = false
    public private(set) var autoWakeArmedAt: Date?
    public private(set) var lastEvaluationAt: Date

    private var cycleStart: Date
    private var lastKnownInputAt: Date?
    private var hasObservedInput = false
    private var wasPaused: Bool
    private var previousExceptionActive = false
    private var hasObservedDisplayState = false
    /// Previous stored recovery state, restored when a disable command fails before changing state.
    private var disabledTargetBeforePending: DisplayDescriptor?
    private var recoveryUnconfirmedBeforePending = false

    public init(
        settings: Settings,
        persisted: PersistedEngineState = PersistedEngineState(),
        now: Date,
        configuration: EngineConfiguration = EngineConfiguration()
    ) {
        self.settings = settings
        self.persisted = persisted
        self.configuration = configuration
        self.lastEvaluationAt = now
        self.cycleStart = now
        self.wasPaused = RulesEngine.pauseStatus(for: persisted, at: now) != PauseStatus.none

        // An expired timed pause from a previous run is simply gone.
        if !wasPaused, persisted.pauseUntil != nil {
            self.persisted.pauseUntil = nil
        }
    }

    // MARK: - Settings and pause

    public mutating func updateSettings(_ newSettings: Settings, now: Date) {
        let old = settings
        settings = newSettings

        let idleWasEnabled = old.idleEnabled || old.nightIdleEnabled
        let idleIsEnabled = newSettings.idleEnabled || newSettings.nightIdleEnabled
        if idleIsEnabled, !idleWasEnabled {
            resetCycle(at: now)
        }
        if newSettings.scheduleEnabled, !old.scheduleEnabled {
            // Enabling the schedule must not backfill an occurrence that already passed.
            lastEvaluationAt = now
        }
    }

    public func pauseStatus(at now: Date) -> PauseStatus {
        RulesEngine.pauseStatus(for: persisted, at: now)
    }

    public static func pauseStatus(for state: PersistedEngineState, at now: Date) -> PauseStatus {
        if state.pauseIndefinitely { return .indefinite }
        if let until = state.pauseUntil {
            return now < until ? .until(until) : .none
        }
        return .none
    }

    public mutating func pause(for duration: TimeInterval?, now: Date) {
        if let duration {
            persisted.pauseUntil = now.addingTimeInterval(duration)
            persisted.pauseIndefinitely = false
        } else {
            persisted.pauseUntil = nil
            persisted.pauseIndefinitely = true
        }
        // Input during the pause must not immediately wake the monitor when the pause ends.
        autoWakeArmedAt = nil
    }

    public mutating func resume(now: Date) {
        persisted.pauseUntil = nil
        persisted.pauseIndefinitely = false
        wasPaused = false
        lastEvaluationAt = now
        resetCycle(at: now)
        rearmAutoWakeIfNeeded(at: now)
    }

    /// Called on Mac wake. Missed schedule occurrences are skipped, not replayed.
    public mutating func handleWake(at now: Date) {
        lastEvaluationAt = now
        resetCycle(at: now)
        hasObservedInput = false
        lastKnownInputAt = nil
    }

    /// Explicitly report any external discontinuity of the evaluation clock (sleep, clock jump).
    public mutating func handleDiscontinuity(at now: Date) {
        lastEvaluationAt = now
        resetCycle(at: now)
    }

    // MARK: - Manual commands

    /// Manual disconnect bypasses automation pause and every idle exception.
    public mutating func manualOff(now: Date, snapshot: DisplaySnapshot) -> ManualCommandResult {
        guard snapshot.isReliable else { return .observationUnavailable }
        switch resolveExternalTarget(in: snapshot) {
        case .unique(let target):
            guard canDisable(target) else { return .recoveryPending }
            stageDisableTarget(target)
            idleCycleCompleted = true
            return .command(Command(action: .off, reason: .manual, issuedAt: now, target: target))
        case .noExternal:
            return .noTarget
        case .ambiguous(let displays):
            return .ambiguous(count: displays.count)
        }
    }

    /// Explicit reconnect. Only emitted when a monitor previously disabled by this app is known
    /// and the active display list does not already contain the target.
    /// Updates the staged recovery descriptor to the display ID actually resolved immediately
    /// before the disable syscall.
    public mutating func updatePendingDisableTarget(_ actual: DisplayDescriptor) {
        persisted.recoveryState = RecoveryLifecycle.updateTarget(persisted.recoveryState, actual: actual)
    }

    public func manualOn(now: Date, snapshot: DisplaySnapshot) -> ManualCommandResult {
        guard snapshot.isReliable else { return .observationUnavailable }
        switch resolveExternalTarget(in: snapshot) {
        case .ambiguous(let displays):
            return .ambiguous(count: displays.count)
        case .unique:
            return .alreadyActive
        case .noExternal:
            guard let target = persisted.softwareDisabledTarget else { return .noTarget }
            return .command(
                Command(action: .on, reason: .manual, issuedAt: now, targetToEnable: target)
            )
        }
    }

    // MARK: - Evaluation

    /// Evaluates all rules. At most one command is returned per call.
    public mutating func tick(
        now: Date,
        snapshot: DisplaySnapshot,
        activity: ActivitySnapshot,
        rawExceptions: [IdleException] = []
    ) -> [Command] {
        let calendar = configuration.calendarProvider()
        let previousEvaluation = lastEvaluationAt
        var skipSchedule = false
        var resetCycleNow = updateEvaluationClock(now: now, skipSchedule: &skipSchedule)
        let pausedNow = applyPauseTransition(now: now, resetCycleNow: &resetCycleNow, skipSchedule: &skipSchedule)

        // Display state can start a new idle cycle (e.g. the monitor was turned on by its physical button).
        // Never interpret a failed display enumeration as a state change.
        if snapshot.isReliable, reconcile(snapshot: snapshot) {
            resetCycleNow = true
        }

        if updateExceptions(rawExceptions: rawExceptions) {
            resetCycleNow = true
        }

        let newInput = observeInput(activity: activity)
        applyCycleStart(now: now, newInput: newInput, resetCycleNow: resetCycleNow, lastInput: activity.lastInputAt)
        updateDerivedIdleState(now: now, calendar: calendar, activity: activity)

        // While paused, during a discontinuity, or with an unreliable display snapshot no
        // automatic command is generated and schedule events are not consumed.
        if pausedNow || skipSchedule || !snapshot.isReliable {
            lastEvaluationAt = now
            return []
        }

        let resolution = resolveExternalTarget(in: snapshot)
        let scheduleTriggered = evaluateSchedule(
            previousEvaluation: previousEvaluation,
            now: now,
            calendar: calendar
        )
        // Fail-safe: if input activity could not be read, never fire an idle rule from a guess.
        let idleTrigger = activity.lastInputAt == nil ? nil : evaluateIdleTrigger(resolution: resolution)
        if let target = resolution.uniqueDisplay, scheduleTriggered || idleTrigger != nil {
            let reason: CommandReason = scheduleTriggered ? .strictSchedule : (idleTrigger ?? .idle)
            guard canDisable(target) else {
                lastEvaluationAt = now
                return []
            }
            stageDisableTarget(target)
            idleCycleCompleted = true
            lastEvaluationAt = now
            return [Command(action: .off, reason: reason, issuedAt: now, target: target)]
        }

        if let wakeCommand = evaluateAutoWake(resolution: resolution, activity: activity, now: now) {
            lastEvaluationAt = now
            return [wakeCommand]
        }

        lastEvaluationAt = now
        return []
    }

    /// Applies the observed result of a command returned by `tick` or a manual method.
    public mutating func recordResult(
        for command: Command,
        outcome: CommandOutcome,
        finishedAt: Date,
        snapshotAfter: DisplaySnapshot
    ) {
        let targetName = command.action == .off ? command.target?.name : command.targetToEnable?.name
        persisted.lastCommand = CommandRecord(
            action: command.action,
            reason: command.reason,
            startedAt: command.issuedAt,
            finishedAt: finishedAt,
            outcome: outcome,
            displayName: (targetName?.isEmpty == false) ? targetName : nil
        )

        switch command.action {
        case .off:
            if let target = command.target {
                let previous = disabledTargetBeforePending.map {
                    RecoveryState(target: $0, unconfirmed: recoveryUnconfirmedBeforePending)
                }
                let staged = persisted.recoveryState ?? RecoveryState(target: target, unconfirmed: true)
                persisted.recoveryState = RecoveryLifecycle.afterDisable(
                    previous: previous,
                    staged: staged,
                    outcome: outcome
                )
                switch outcome {
                case .confirmed, .sentUnconfirmed:
                    if command.reason.isAutomaticDisconnect {
                        autoWakeEligible = true
                        autoWakeArmedAt = finishedAt
                        autoWakeConsumed = false
                    } else {
                        clearAutoWake()
                    }
                case .failed:
                    clearAutoWake()
                }
            } else {
                clearAutoWake()
            }
            disabledTargetBeforePending = nil
            recoveryUnconfirmedBeforePending = false
        case .on:
            if case .confirmed = outcome {
                persisted.recoveryUnconfirmed = false
                clearAutoWake()
            }
        // On enable failure keep `softwareDisabledTarget` so the user can retry.
        }

        if snapshotAfter.isReliable, reconcile(snapshot: snapshotAfter) {
            resetCycle(at: finishedAt)
        }
    }

    // MARK: - Queries for UI/diagnostics

    public func nextScheduleOccurrence(after now: Date) -> Date? {
        guard settings.scheduleEnabled else { return nil }
        let calendar = configuration.calendarProvider()
        return Schedule.nextOccurrence(
            after: now,
            minuteOfDay: settings.scheduleMinuteOfDay,
            weekdays: settings.scheduleWeekdays,
            calendar: calendar
        )
    }

    /// Remaining time until the applicable idle rule fires right now, if it is counting down.
    public func idleRemaining(at now: Date) -> TimeInterval? {
        guard let timeout = applicableTimeout,
            !idleCycleCompleted,
            activeExceptions.isEmpty,
            !wasPaused,
            case .active = monitorState
        else { return nil }
        return max(0, timeout - effectiveIdle)
    }

    // MARK: - Tick steps

    private mutating func updateEvaluationClock(now: Date, skipSchedule: inout Bool) -> Bool {
        let gap = now.timeIntervalSince(lastEvaluationAt)
        guard gap < -0.5 || gap > configuration.maximumPollGap else { return false }
        lastEvaluationAt = now
        skipSchedule = true
        return true
    }

    private mutating func applyPauseTransition(
        now: Date,
        resetCycleNow: inout Bool,
        skipSchedule: inout Bool
    ) -> Bool {
        let pausedNow = pauseStatus(at: now) != .none
        let pauseJustStarted = pausedNow && !wasPaused
        let pauseJustEnded = !pausedNow && wasPaused

        if pauseJustStarted {
            // Keys/mouse pressed during a pause must not arm an immediate wake for an old disconnect.
            autoWakeArmedAt = nil
        }
        if pauseJustEnded {
            if !persisted.pauseIndefinitely { persisted.pauseUntil = nil }
            resetCycleNow = true
            lastEvaluationAt = now
            skipSchedule = true
            rearmAutoWakeIfNeeded(at: now)
        }
        wasPaused = pausedNow
        return pausedNow
    }

    private mutating func updateExceptions(rawExceptions: [IdleException]) -> Bool {
        // Exceptions only affect idle timers. Strict schedule is evaluated regardless.
        let filtered = filterExceptions(rawExceptions, settings: settings)
        activeExceptions = filtered
        let exceptionActive = !filtered.isEmpty
        let exceptionJustEnded = previousExceptionActive && !exceptionActive
        previousExceptionActive = exceptionActive
        return exceptionJustEnded
    }

    private mutating func observeInput(activity: ActivitySnapshot) -> Bool {
        let lastInput = activity.lastInputAt
        var newInput = false
        if !hasObservedInput {
            hasObservedInput = true
            lastKnownInputAt = lastInput
        } else if let current = lastInput {
            if let known = lastKnownInputAt {
                if current > known.addingTimeInterval(0.001) {
                    newInput = true
                }
            } else {
                newInput = true
            }
            lastKnownInputAt = current
        }
        if let lastInput {
            lastKnownInputAt = lastInput
        }
        return newInput
    }

    private mutating func applyCycleStart(now: Date, newInput: Bool, resetCycleNow: Bool, lastInput: Date?) {
        if resetCycleNow {
            cycleStart = now
            idleCycleCompleted = false
        } else if newInput {
            cycleStart = min(now, lastInput ?? now)
            idleCycleCompleted = false
        }
    }

    private mutating func updateDerivedIdleState(now: Date, calendar: Calendar, activity: ActivitySnapshot) {
        let minuteOfDay = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        inNightWindow =
            settings.nightIdleEnabled
            && Schedule.isMinute(minuteOfDay, inIntervalFrom: settings.nightStartMinute, to: settings.nightEndMinute)

        let rawIdle: TimeInterval
        if let lastInput = activity.lastInputAt {
            rawIdle = max(0, now.timeIntervalSince(lastInput))
        } else {
            rawIdle = max(0, now.timeIntervalSince(cycleStart))
        }
        let cappedIdle = max(0, now.timeIntervalSince(cycleStart))
        effectiveIdle = min(rawIdle, cappedIdle)

        if inNightWindow {
            applicableIdleRule = .night
            applicableTimeout = settings.nightTimeoutSeconds
        } else if settings.idleEnabled {
            applicableIdleRule = .day
            applicableTimeout = settings.idleTimeoutSeconds
        } else {
            applicableIdleRule = nil
            applicableTimeout = nil
        }
    }

    private mutating func evaluateSchedule(previousEvaluation: Date, now: Date, calendar: Calendar) -> Bool {
        guard settings.scheduleEnabled else { return false }
        guard
            let occurrence = Schedule.dueOccurrence(
                previous: previousEvaluation,
                now: now,
                minuteOfDay: settings.scheduleMinuteOfDay,
                weekdays: settings.scheduleWeekdays,
                calendar: calendar
            )
        else { return false }

        let key = Schedule.occurrenceKey(for: occurrence, calendar: calendar)
        if let lastKey = persisted.lastHandledScheduleKey, key <= lastKey {
            return false
        }
        // Mark as handled even if the monitor is currently absent or ambiguous:
        // a schedule occurrence is never replayed later.
        persisted.lastHandledScheduleKey = key
        persisted.lastHandledScheduleAt = occurrence
        return true
    }

    private func evaluateIdleTrigger(resolution: TargetResolution) -> CommandReason? {
        // Idle never fires while an idle exception is active.
        guard case .unique = resolution,
            activeExceptions.isEmpty,
            !idleCycleCompleted,
            let timeout = applicableTimeout,
            let rule = applicableIdleRule,
            effectiveIdle + 0.000_001 >= timeout
        else { return nil }
        return rule == .night ? .nightIdle : .idle
    }

    private mutating func evaluateAutoWake(
        resolution: TargetResolution,
        activity: ActivitySnapshot,
        now: Date
    ) -> Command? {
        // Automatic wake from input after an automatic disconnect only.
        guard resolution.isNoExternal,
            autoWakeEligible,
            !autoWakeConsumed,
            persisted.softwareDisabledTarget != nil,
            settings.autoWakeMode != .off,
            let armedAt = autoWakeArmedAt
        else { return nil }

        var wakeReason: CommandReason?
        if let keyAt = activity.lastKeyAt, keyAt > armedAt {
            wakeReason = .autoWakeKeyboard
        } else if settings.autoWakeMode == .keyboardAndMouse,
            let mouseAt = activity.lastMouseAt,
            mouseAt > armedAt
        {
            wakeReason = .autoWakeMouse
        }

        guard let wakeReason, let target = persisted.softwareDisabledTarget else { return nil }
        autoWakeConsumed = true
        return Command(action: .on, reason: wakeReason, issuedAt: now, targetToEnable: target)
    }

    // MARK: - Private state helpers

    /// Records the recovery target before a disable command is executed, so a crash between the
    /// system call and result handling cannot lose the information needed to turn the monitor on.
    private func canDisable(_ target: DisplayDescriptor) -> Bool {
        canReplaceRecoveryTarget(existing: persisted.softwareDisabledTarget, with: target)
    }

    private mutating func stageDisableTarget(_ target: DisplayDescriptor) {
        disabledTargetBeforePending = persisted.softwareDisabledTarget
        recoveryUnconfirmedBeforePending = persisted.recoveryUnconfirmed
        // Persist the target as pending before the syscall: even a crash after the call but
        // before its result is handled must not discard the target while the monitor still
        // appears active (a late disconnect may follow).
        persisted.recoveryState = RecoveryLifecycle.stage(previous: persisted.recoveryState, target: target)
    }

    private mutating func clearAutoWake() {
        autoWakeEligible = false
        autoWakeArmedAt = nil
        autoWakeConsumed = false
    }

    private mutating func resetCycle(at now: Date) {
        cycleStart = now
        idleCycleCompleted = false
    }

    private mutating func rearmAutoWakeIfNeeded(at now: Date) {
        if autoWakeEligible, persisted.softwareDisabledTarget != nil {
            autoWakeArmedAt = now
            autoWakeConsumed = false
        }
    }

    /// Reconciles the observed display snapshot. Returns true when an active monitor appeared
    /// from a non-active state, which must start a fresh idle cycle.
    @discardableResult
    private mutating func reconcile(snapshot: DisplaySnapshot) -> Bool {
        let oldState = monitorState
        let hadObservedBefore = hasObservedDisplayState
        hasObservedDisplayState = true
        // Shared recovery rules: clear only a confirmed target that is active again; keep an
        // unconfirmed target even while its monitor is still listed, and resolve unconfirmed
        // once the monitor is observably absent.
        persisted.recoveryState = RecoveryLifecycle.afterObservation(persisted.recoveryState, snapshot: snapshot)
        switch resolveExternalTarget(in: snapshot) {
        case .unique(let target):
            var wasAbsent = hadObservedBefore
            if case .active = oldState { wasAbsent = false }
            let pendingRecoveryForTarget =
                persisted.recoveryUnconfirmed
                && persisted.softwareDisabledTarget?.isSameMonitor(as: target) == true
            if !pendingRecoveryForTarget {
                clearAutoWake()
            }
            monitorState = .active(target)
            return wasAbsent

        case .noExternal:
            if persisted.softwareDisabledTarget != nil {
                monitorState = .softwareOff
            } else {
                monitorState = .unknown
                clearAutoWake()
            }
            return false

        case .ambiguous(let displays):
            // Keep any stored recovery target until that exact monitor is restored.
            clearAutoWake()
            let newState = MonitorState.ambiguous(count: displays.count)
            monitorState = newState
            return hadObservedBefore && oldState != newState
        }
    }
}

extension TargetResolution {
    fileprivate var uniqueDisplay: DisplayDescriptor? {
        if case .unique(let display) = self { return display }
        return nil
    }

    fileprivate var isNoExternal: Bool {
        if case .noExternal = self { return true }
        return false
    }
}
