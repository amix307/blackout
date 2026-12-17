import Foundation
import BlackoutCore
import BlackoutSystem
import BlackoutPresentation

func formatSeconds(_ seconds: Double) -> String {
    seconds == seconds.rounded() ? String(Int(seconds)) : String(format: "%.1f", seconds)
}

func printNoReliableSnapshot(_ snapshot: DisplaySnapshot, localization loc: Localization) -> Int32 {
    print(loc.displayObservationError(snapshot.observationError ?? "unknown"))
    return 1
}

private struct HardwareStateSaveError: Error {}

@discardableResult
func clearHardwareState(_ store: FileStore, localization loc: Localization) -> Bool {
    let url = store.hardwareTestURL
    guard FileManager.default.fileExists(atPath: url.path) else { return true }
    do {
        try FileManager.default.removeItem(at: url)
        return true
    } catch {
        if !FileManager.default.fileExists(atPath: url.path) { return true }
        print(
            loc.t(
                "Не удалось удалить файл восстановления hardware-test.json (\(error.localizedDescription)); файл оставлен.",
                "Could not remove the recovery file hardware-test.json (\(error.localizedDescription)); the file was kept."
            ))
        return false
    }
}

func readHardwareState(_ store: FileStore) throws -> HardwareTestState? {
    let url = store.hardwareTestURL
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let data = try Data(contentsOf: url)
    return try JSONCoding.makeDecoder().decode(HardwareTestState.self, from: data)
}

func writeHardwareState(_ store: FileStore, state: HardwareTestState) throws {
    try FileManager.default.createDirectory(at: store.directoryURL, withIntermediateDirectories: true)
    let data = try JSONCoding.makeEncoder().encode(state)
    try data.write(to: store.hardwareTestURL, options: .atomic)
}

@discardableResult
func persistRecoveryState(
    _ store: FileStore,
    recovery: RecoveryState?,
    disabledAt: Date,
    localization loc: Localization
) -> Bool {
    guard let recovery else {
        return clearHardwareState(store, localization: loc)
    }
    do {
        try writeHardwareState(
            store,
            state: HardwareTestState(recovery: recovery, disabledAt: disabledAt)
        )
        return true
    } catch {
        print(
            loc.t(
                "Не удалось сохранить данные для восстановления (\(error.localizedDescription)).",
                "Could not save recovery state (\(error.localizedDescription))."
            ))
        return false
    }
}

private func loadExistingHardwareState(
    _ store: FileStore,
    localization loc: Localization
) -> (loaded: Bool, state: HardwareTestState?) {
    do {
        return (true, try readHardwareState(store))
    } catch {
        print(
            loc.t(
                "Не удалось прочитать сохранённую цель hardware-test.json (\(error.localizedDescription)); файл не изменён, команда не отправлена.",
                "Could not read the saved target from hardware-test.json (\(error.localizedDescription)); the file was left untouched and no command was sent."
            ))
        return (false, nil)
    }
}

/// Stages a disable operation with transaction semantics: the previous recovery record is kept
/// in memory, another monitor's target is never overwritten, and the new pending state is on disk
/// before any system call.
private func stageRecovery(
    store: FileStore,
    previous: HardwareTestState?,
    target: DisplayDescriptor,
    localization loc: Localization
) -> (staged: RecoveryState, disabledAt: Date)? {
    guard let staged = RecoveryLifecycle.stage(previous: previous?.recoveryState, target: target) else {
        print(
            loc.t(
                "Уже сохранена неразрешённая цель восстановления другого монитора — сначала восстановите её (blackoutctl on) или удалите hardware-test.json.",
                "An unresolved recovery target for another monitor is saved — restore it first (blackoutctl on) or remove hardware-test.json."
            ))
        return nil
    }
    let disabledAt = Date()
    guard persistRecoveryState(store, recovery: staged, disabledAt: disabledAt, localization: loc) else {
        return nil
    }
    return (staged, disabledAt)
}

/// Saves the descriptor actually resolved immediately before the disable syscall, then applies
/// the command outcome transactionally (restoring the previous record on failure).
@MainActor
private func disableWithRecovery(
    service: DisplayService,
    store: FileStore,
    target: DisplayDescriptor,
    previous: HardwareTestState?,
    staged: RecoveryState,
    disabledAt: Date,
    localization loc: Localization
) async -> (
    outcome: CommandOutcome, snapshotAfter: DisplaySnapshot, actualTarget: DisplayDescriptor,
    recoveryAfter: RecoveryState?
) {
    var stagedState = staged
    var actualTarget = staged.target
    let result = await service.disableAndConfirm(target: target) { resolved in
        guard let updated = RecoveryLifecycle.updateTarget(stagedState, actual: resolved) else {
            throw HardwareStateSaveError()
        }
        do {
            try writeHardwareState(
                store,
                state: HardwareTestState(recovery: updated, disabledAt: disabledAt)
            )
        } catch {
            print(
                loc.t(
                    "Не удалось сохранить данные для восстановления (\(error.localizedDescription)) — монитор не отключён.",
                    "Could not save recovery state (\(error.localizedDescription)) — the monitor was not turned off."
                ))
            throw HardwareStateSaveError()
        }
        stagedState = updated
        actualTarget = updated.target
    }
    let after = RecoveryLifecycle.afterDisable(
        previous: previous?.recoveryState,
        staged: stagedState,
        outcome: result.outcome
    )
    persistRecoveryState(store, recovery: after, disabledAt: disabledAt, localization: loc)
    return (result.outcome, result.snapshotAfter, actualTarget, after)
}

/// Enables the monitor and reconciles the recovery record using the shared observation rules.
/// An unconfirmed turn-off whose monitor is still active keeps its recovery record.
@MainActor
private func enableWithRecovery(
    service: DisplayService,
    store: FileStore,
    target: DisplayDescriptor,
    recovery: RecoveryState?,
    disabledAt: Date,
    localization loc: Localization
) async -> (outcome: CommandOutcome, snapshotAfter: DisplaySnapshot, stateSaved: Bool) {
    var stateSaved = true
    let before = service.snapshot()
    let reconciled = RecoveryLifecycle.afterObservation(recovery, snapshot: before)
    if reconciled != recovery {
        stateSaved =
            persistRecoveryState(store, recovery: reconciled, disabledAt: disabledAt, localization: loc)
            && stateSaved
    }
    let on = await service.enableAndConfirm(target: target)
    let after = RecoveryLifecycle.afterObservation(reconciled, snapshot: on.snapshotAfter)
    if after != reconciled {
        stateSaved =
            persistRecoveryState(store, recovery: after, disabledAt: disabledAt, localization: loc)
            && stateSaved
    }
    return (on.outcome, on.snapshotAfter, stateSaved)
}

@MainActor
func runCycle(
    service: DisplayService,
    store: FileStore,
    offSeconds: Double,
    localization loc: Localization
) async -> Int32 {
    let before = service.snapshot()
    guard before.isReliable else { return printNoReliableSnapshot(before, localization: loc) }
    guard case .unique(let target) = resolveExternalTarget(in: before) else {
        print(
            loc.t(
                "Нет единственного активного внешнего монитора — тест отменён.",
                "No single active external monitor — test cancelled."))
        printSnapshot(before, localization: loc)
        return 1
    }
    guard service.supportsProgrammaticEnable else {
        print(
            loc.t(
                "Системная функция отключения не найдена — тест отменён.",
                "System turn-off function not found — test cancelled."))
        return 1
    }
    let loaded = loadExistingHardwareState(store, localization: loc)
    guard loaded.loaded,
        let staged = stageRecovery(
            store: store, previous: loaded.state, target: target, localization: loc)
    else { return 1 }

    print(loc.t("ЯВНЫЙ АППАРАТНЫЙ ТЕСТ", "EXPLICIT HARDWARE TEST"))
    print(loc.t("Цель: ", "Target: ") + DisplayTextFormatter.describe(target, using: loc))
    let seconds = formatSeconds(offSeconds)
    print(
        loc.t(
            "Возврат изображения: программное включение через \(service.mechanismName ?? "?") через \(seconds) с; если оно не сработает — кнопка питания монитора или переподключение кабеля.",
            "Restore: programmatic turn-on via \(service.mechanismName ?? "?") after \(seconds) s; if it fails — use the monitor’s power button or reconnect the cable."
        ))
    print(loc.t("Отключение…", "Turning off…"))
    let off = await disableWithRecovery(
        service: service,
        store: store,
        target: target,
        previous: loaded.state,
        staged: staged.staged,
        disabledAt: staged.disabledAt,
        localization: loc
    )
    let executedTarget = off.actualTarget
    print(loc.t("Результат отключения: ", "Turn-off result: ") + off.outcome.title(using: loc))
    printSnapshot(off.snapshotAfter, localization: loc)
    if case .failed = off.outcome {
        print(
            loc.t(
                "ИТОГ: отключение не выполнено. Если изображение не вернулось, нажмите кнопку питания монитора или переподключите кабель.",
                "RESULT: turn-off failed. If the picture did not return, press the monitor’s power button or reconnect the cable."
            ))
        return 1
    }
    print(loc.t("Ожидание \(seconds) с без сигнала…", "Waiting \(seconds) s without signal…"))
    try? await Task.sleep(for: .seconds(offSeconds))

    print(loc.t("Включение обратно…", "Turning back on…"))
    let on = await enableWithRecovery(
        service: service,
        store: store,
        target: executedTarget,
        recovery: off.recoveryAfter,
        disabledAt: staged.disabledAt,
        localization: loc
    )
    print(loc.t("Результат включения: ", "Turn-on result: ") + on.outcome.title(using: loc))
    printSnapshot(on.snapshotAfter, localization: loc)
    let targetActiveAgain =
        on.snapshotAfter.isReliable
        && on.snapshotAfter.active.contains { $0.isSameMonitor(as: executedTarget) }
    if case .confirmed = off.outcome, case .confirmed = on.outcome, targetActiveAgain, on.stateSaved {
        print(
            loc.t(
                "ИТОГ: отключение и программное включение подтверждены.",
                "RESULT: turn-off and programmatic turn-on confirmed."))
        return 0
    }
    print(
        loc.t(
            "ИТОГ: тест не подтверждён полностью. Если изображение не вернулось, нажмите кнопку питания монитора или переподключите кабель.",
            "RESULT: the test was not fully confirmed. If the picture did not return, press the monitor’s power button or reconnect the cable."
        ))
    return 1
}

@MainActor
func runOff(service: DisplayService, store: FileStore, hold: Bool, autoSeconds: Double, localization loc: Localization)
    async -> Int32
{
    let before = service.snapshot()
    guard before.isReliable else { return printNoReliableSnapshot(before, localization: loc) }
    guard case .unique(let target) = resolveExternalTarget(in: before) else {
        print(
            loc.t(
                "Нет единственного активного внешнего монитора — команда не отправлена.",
                "No single active external monitor — command not sent."))
        printSnapshot(before, localization: loc)
        return 1
    }
    let loaded = loadExistingHardwareState(store, localization: loc)
    guard loaded.loaded,
        let staged = stageRecovery(
            store: store, previous: loaded.state, target: target, localization: loc)
    else { return 1 }
    let off = await disableWithRecovery(
        service: service,
        store: store,
        target: target,
        previous: loaded.state,
        staged: staged.staged,
        disabledAt: staged.disabledAt,
        localization: loc
    )
    let executedTarget = off.actualTarget
    print(loc.t("Отключение: ", "Turn-off: ") + off.outcome.title(using: loc))

    if case .failed = off.outcome {
        return 1
    }
    let offConfirmed: Bool
    if case .confirmed = off.outcome {
        offConfirmed = true
    } else {
        offConfirmed = false
        print(
            loc.t(
                "Состояние отключения не подтверждено; цель сохранена для blackoutctl on.",
                "Turn-off state is not confirmed; the target is kept for blackoutctl on."
            ))
    }

    if !hold {
        let seconds = formatSeconds(autoSeconds)
        print(
            loc.t(
                "Монитор будет включён обратно через \(seconds) с. Для возврата вручную: blackoutctl on",
                "The monitor will be turned back on in \(seconds) s. To restore it manually: blackoutctl on"
            ))
        try? await Task.sleep(for: .seconds(autoSeconds))
        let on = await enableWithRecovery(
            service: service,
            store: store,
            target: executedTarget,
            recovery: off.recoveryAfter,
            disabledAt: staged.disabledAt,
            localization: loc
        )
        print(loc.t("Включение: ", "Turn-on: ") + on.outcome.title(using: loc))
        if case .confirmed = on.outcome, on.snapshotAfter.isReliable, on.stateSaved {
            return offConfirmed ? 0 : 1
        }
        return 1
    }
    if !offConfirmed {
        print(
            loc.t(
                "Вернуть монитор при необходимости: blackoutctl on (или кнопкой питания / переподключением кабеля).",
                "To restore the monitor if needed: blackoutctl on (or the power button / reconnect the cable)."
            ))
        return 1
    }
    print(
        loc.t(
            "Монитор оставлен отключённым. Вернуть: blackoutctl on (или кнопкой питания / переподключением кабеля).",
            "The monitor is left off. To restore: blackoutctl on (or the power button / reconnect the cable)."
        ))
    print(
        loc.t("Сохранённая цель: ", "Stored target: ")
            + "id=\(executedTarget.id) \(executedTarget.displayName(using: loc))")
    return 0
}

@MainActor
func runOn(service: DisplayService, store: FileStore, localization loc: Localization) async -> Int32 {
    let snapshot = service.snapshot()
    guard snapshot.isReliable else { return printNoReliableSnapshot(snapshot, localization: loc) }
    let loaded = loadExistingHardwareState(store, localization: loc)
    guard loaded.loaded else { return 1 }
    let storedState = loaded.state
    switch resolveExternalTarget(in: snapshot) {
    case .unique(let active):
        if let storedState, !active.isSameMonitor(as: storedState.target) {
            print(
                loc.t(
                    "Активен другой внешний монитор (id=\(active.id) \(active.displayName(using: loc))); сохранённая цель не изменена. Команда включения не отправлена.",
                    "A different external monitor is active (id=\(active.id) \(active.displayName(using: loc))); the saved target is kept. No turn-on command was sent."
                ))
            return 1
        }
        let reconciled = RecoveryLifecycle.afterObservation(storedState?.recoveryState, snapshot: snapshot)
        if let reconciled, reconciled.unconfirmed {
            print(
                loc.t(
                    "Внешний монитор сейчас активен (id=\(active.id) \(active.displayName(using: loc))), но предыдущее отключение не подтверждено; цель восстановления сохранена — запустите blackoutctl on ещё раз, если монитор погаснет.",
                    "The external monitor is active now (id=\(active.id) \(active.displayName(using: loc))), but the previous turn-off was not confirmed; the recovery target is kept — run blackoutctl on again if the monitor turns off."
                ))
            return 1
        }
        if storedState != nil, reconciled == nil {
            guard clearHardwareState(store, localization: loc) else { return 1 }
        }
        print(
            loc.t(
                "Внешний монитор уже активен: id=\(active.id) \(active.displayName(using: loc)). Команда включения не требуется.",
                "The external monitor is already active: id=\(active.id) \(active.displayName(using: loc)). No turn-on command needed."
            ))
        return 0
    case .ambiguous(let displays):
        print(
            loc.t(
                "Подключено несколько внешних мониторов (\(displays.count)) — команда включения не отправлена.",
                "Several external monitors are connected (\(displays.count)) — turn-on command not sent."
            ))
        printSnapshot(snapshot, localization: loc)
        return 1
    case .noExternal:
        break
    }
    guard let state = storedState else {
        print(
            loc.t(
                "Нет сохранённой цели от команды blackoutctl off. Если монитор выключен, включите его кнопкой питания или переподключите кабель.",
                "No stored target from the blackoutctl off command. If the monitor is off, turn it on with its power button or reconnect the cable."
            ))
        return 1
    }
    let reconciled = RecoveryLifecycle.afterObservation(state.recoveryState, snapshot: snapshot)
    guard let recovery = reconciled else {
        return clearHardwareState(store, localization: loc) ? 0 : 1
    }
    if recovery != state.recoveryState {
        persistRecoveryState(store, recovery: recovery, disabledAt: state.disabledAt, localization: loc)
    }
    print(
        loc.t("Включение сохранённой цели: ", "Turning on the stored target: ")
            + DisplayTextFormatter.describe(state.target, using: loc))
    let on = await enableWithRecovery(
        service: service,
        store: store,
        target: state.target,
        recovery: recovery,
        disabledAt: state.disabledAt,
        localization: loc
    )
    print(loc.t("Результат включения: ", "Turn-on result: ") + on.outcome.title(using: loc))
    printSnapshot(on.snapshotAfter, localization: loc)
    if case .confirmed = on.outcome, on.snapshotAfter.isReliable, on.stateSaved {
        return 0
    }
    return 1
}

@MainActor
func runCLI(_ arguments: [String]) async -> Int32 {
    let store = FileStore()
    let languageSettings: Settings
    if case .loaded(let loaded, _) = store.loadSettings() {
        languageSettings = loaded
    } else {
        languageSettings = Settings()
    }
    let loc = Localization(preference: languageSettings.language, preferredLanguages: Locale.preferredLanguages)

    let command: CLICommand
    switch CLIOptions.parse(arguments) {
    case .success(let parsed):
        command = parsed
    case .failure(let error):
        FileHandle.standardError.write(Data((loc.cliArgumentError(error) + "\n").utf8))
        return 2
    }

    switch command {
    case .help:
        print(loc.cliUsage)
        return 0
    case .status:
        let service = DisplayService()
        let detector = ExceptionDetector()
        printStatus(service: service, store: store, detector: detector, localization: loc)
        return 0
    case .probe:
        let detector = ExceptionDetector()
        printProbe(detector: detector, localization: loc)
        return 0
    case .list:
        let service = DisplayService()
        printSnapshot(service.snapshot(), localization: loc)
        return 0
    case .testCycle(let offSeconds):
        let service = DisplayService()
        return await runCycle(service: service, store: store, offSeconds: offSeconds, localization: loc)
    case .off(let hold, let autoSeconds):
        let service = DisplayService()
        return await runOff(service: service, store: store, hold: hold, autoSeconds: autoSeconds, localization: loc)
    case .on:
        let service = DisplayService()
        return await runOn(service: service, store: store, localization: loc)
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
let exitCode = await runCLI(arguments)
exit(exitCode)
