import AppKit
import BlackoutCore
import BlackoutPresentation
import BlackoutSystem

@MainActor
extension AppController {
    // MARK: - Polling and command execution

    var isExecutingCommand: Bool { pendingCommandCount > 0 }

    func pollNow(reason: String) {
        guard isStarted, !isPolling, !isExecutingCommand else { return }
        isPolling = true
        defer { isPolling = false }

        let now = Date()
        let snapshot = displayService.snapshot()
        let activity = activityReader.read(now: now)
        let rawExceptions = detector.detect(settings: settings)
        let commands = engine.tick(now: now, snapshot: snapshot, activity: activity, rawExceptions: rawExceptions)

        lastSnapshot = snapshot
        lastActivity = activity
        lastRawExceptions = rawExceptions
        lastTickDate = now
        if let noticeUntil, now >= noticeUntil {
            notice = nil
            self.noticeUntil = nil
        }

        if reason != "timer", reason != "after-command" {
            let active = snapshot.active.map { "\($0.id):\($0.technicalName)" }
            let online = snapshot.online.map { "\($0.id):\($0.technicalName)" }
            let idle = String(format: "%.1f", engine.effectiveIdle)
            let observation = snapshot.observationError.map { " error=\($0)" } ?? ""
            logger.log(
                "POLL \(reason) active=\(active) online=\(online) state=\(stateLogName(engine.monitorState)) "
                    + "idle=\(idle)s exceptions=\(engine.activeExceptions.count)\(observation)"
            )
        }

        // Persist engine decisions (handled schedule occurrence, idle cycle) before a command runs.
        saveStateIfChanged()
        for command in commands {
            enqueueOperation { [weak self] in
                await self?.perform(command, source: reason)
            }
        }
        objectWillChange.send()
        onStateChanged?()
    }

    func enqueueOperation(_ operation: @escaping @MainActor () async -> Void) {
        pendingCommandCount += 1
        let previous = lastCommandTask
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            if self.isStarted, !Task.isCancelled {
                await operation()
            }
            self.pendingCommandCount = max(0, self.pendingCommandCount - 1)
            if self.isStarted, !Task.isCancelled, self.pendingCommandCount == 0 {
                self.pollNow(reason: "after-command")
            }
        }
        lastCommandTask = task
    }

    func perform(_ command: Command, source: String) async {
        let now = Date()
        let paused = engine.pauseStatus(at: now) != .none
        let settingDisabled = command.reason.isAutomatic && !settings.allowsAutomaticCommand(command.reason)
        if command.reason.isAutomatic, paused || settingDisabled {
            logger.log(
                "CMD skipped action=\(command.action.rawValue) reason=\(command.reason.rawValue) "
                    + "paused=\(paused) settingDisabled=\(settingDisabled)"
            )
            let snapshot = displayService.snapshot()
            engine.recordResult(
                for: command,
                outcome: .failed(settingDisabled ? CommandIssue.cancelledBySettings : CommandIssue.cancelledByPause),
                finishedAt: now,
                snapshotAfter: snapshot
            )
            lastSnapshot = snapshot
            saveStateIfChanged()
            objectWillChange.send()
            onStateChanged?()
            rescheduleTimerIfStarted()
            return
        }

        if command.action == .off {
            // Invariant: recovery target must be on disk before the display can be turned off.
            let current = engine.persisted
            do {
                if current != savedPersistedState {
                    try store.saveState(current)
                    savedPersistedState = current
                }
            } catch {
                logger.log("ERROR saving recovery state before disable: \(error.localizedDescription)")
                setNotice(localization.stateSaveFailed(detail: error.localizedDescription))
                let snapshot = displayService.snapshot()
                engine.recordResult(
                    for: command,
                    outcome: .failed(CommandIssue.recoveryStateSaveFailed),
                    finishedAt: Date(),
                    snapshotAfter: snapshot
                )
                lastSnapshot = snapshot
                objectWillChange.send()
                onStateChanged?()
                rescheduleTimerIfStarted()
                return
            }
        }

        let execution = await executor.execute(command, source: source) { [weak self] actualTarget in
            guard let self else { throw CocoaError(.userCancelled) }
            self.engine.updatePendingDisableTarget(actualTarget)
            let state = self.engine.persisted
            try self.store.saveState(state)
            self.savedPersistedState = state
        }
        engine.recordResult(
            for: command,
            outcome: execution.outcome,
            finishedAt: execution.finishedAt,
            snapshotAfter: execution.snapshotAfter
        )
        lastSnapshot = execution.snapshotAfter
        saveStateIfChanged()
        objectWillChange.send()
        onStateChanged?()
        rescheduleTimerIfStarted()
    }

    func saveStateIfChanged() {
        let current = engine.persisted
        guard current != savedPersistedState else { return }
        do {
            try store.saveState(current)
            savedPersistedState = current
        } catch {
            logger.log("ERROR saving state: \(error.localizedDescription)")
            setNotice(localization.stateSaveFailed(detail: error.localizedDescription))
        }
    }

    // MARK: - Manual actions

    func requestManualOff() {
        guard pendingCommandCount == 0 else {
            logger.log("MANUAL off ignored: command already in flight")
            return
        }
        enqueueOperation { [weak self] in
            guard let self else { return }
            let snapshot = self.displayService.snapshot()
            self.lastSnapshot = snapshot
            switch self.engine.manualOff(now: Date(), snapshot: snapshot) {
            case .command(let command):
                self.clearNotice()
                self.saveStateIfChanged()
                await self.perform(command, source: "manual")
            case .noTarget:
                self.setNotice(self.localization.manualOffNoTarget)
                self.logger.log("MANUAL off skipped: no target")
                self.objectWillChange.send()
                self.onStateChanged?()
            case .ambiguous(let count):
                self.setNotice(self.localization.manualOffAmbiguous(count: count))
                self.logger.log("MANUAL off skipped: ambiguous external displays=\(count)")
                self.objectWillChange.send()
                self.onStateChanged?()
            case .alreadyActive:
                break
            case .observationUnavailable:
                self.setNotice(self.localization.manualObservationUnavailable)
                self.logger.log("MANUAL off skipped: display observation failed")
                self.objectWillChange.send()
                self.onStateChanged?()
            case .recoveryPending:
                self.setNotice(self.localization.manualRecoveryPending)
                self.logger.log("MANUAL off skipped: another recovery target is pending")
                self.objectWillChange.send()
                self.onStateChanged?()
            }
        }
    }

    func requestManualOn() {
        guard displayService.supportsProgrammaticEnable else {
            setNotice(localization.manualOnUnavailable)
            objectWillChange.send()
            onStateChanged?()
            return
        }
        guard pendingCommandCount == 0 else {
            logger.log("MANUAL on ignored: command already in flight")
            return
        }
        enqueueOperation { [weak self] in
            guard let self else { return }
            let snapshot = self.displayService.snapshot()
            self.lastSnapshot = snapshot
            switch self.engine.manualOn(now: Date(), snapshot: snapshot) {
            case .command(let command):
                self.clearNotice()
                await self.perform(command, source: "manual")
            case .noTarget:
                self.setNotice(self.localization.manualOnNoTarget)
                self.logger.log("MANUAL on skipped: no stored disabled target")
                self.objectWillChange.send()
                self.onStateChanged?()
            case .ambiguous(let count):
                self.setNotice(self.localization.manualOnAmbiguous(count: count))
                self.objectWillChange.send()
                self.onStateChanged?()
            case .alreadyActive:
                self.setNotice(self.localization.manualOnAlreadyActive)
                self.objectWillChange.send()
                self.onStateChanged?()
            case .observationUnavailable:
                self.setNotice(self.localization.manualObservationUnavailable)
                self.logger.log("MANUAL on skipped: display observation failed")
                self.objectWillChange.send()
                self.onStateChanged?()
            case .recoveryPending:
                self.setNotice(self.localization.manualRecoveryPending)
                self.objectWillChange.send()
                self.onStateChanged?()
            }
        }
    }

    // MARK: - Automation pause

    func pauseAutomation(minutes: Int?) {
        let now = Date()
        engine.pause(for: minutes.map { Double($0) * 60 }, now: now)
        saveStateIfChanged()
        let durationText = minutes.map { "\($0) min" } ?? "indefinitely"
        logger.log("PAUSE automation \(durationText)")
        pollNow(reason: "pause")
        rescheduleTimerIfStarted()
    }

    func resumeAutomation() {
        let now = Date()
        engine.resume(now: now)
        saveStateIfChanged()
        logger.log("RESUME automation")
        pollNow(reason: "resume")
        rescheduleTimerIfStarted()
    }

    // MARK: - Log helpers

    func stateLogName(_ state: MonitorState) -> String {
        switch state {
        case .active(let display): return "active(\(display.id):\(display.technicalName))"
        case .softwareOff: return "softwareOff"
        case .unknown: return "unknown"
        case .ambiguous(let count): return "ambiguous(\(count))"
        }
    }
}
