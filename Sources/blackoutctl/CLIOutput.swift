import Foundation
import BlackoutCore
import BlackoutSystem
import BlackoutPresentation

func printSnapshot(_ snapshot: DisplaySnapshot, localization loc: Localization) {
    if let error = snapshot.observationError {
        print(loc.displayObservationError(error))
        return
    }
    print(loc.t("Активные дисплеи (\(snapshot.active.count)):", "Active displays (\(snapshot.active.count)):"))
    if snapshot.active.isEmpty { print("  — " + loc.t("нет", "none")) }
    for display in snapshot.active {
        print("  • \(DisplayTextFormatter.describe(display, using: loc))")
    }
    print(loc.t("Онлайн-дисплеи (\(snapshot.online.count)):", "Online displays (\(snapshot.online.count)):"))
    if snapshot.online.isEmpty { print("  — " + loc.t("нет", "none")) }
    for display in snapshot.online {
        print("  • \(DisplayTextFormatter.describe(display, using: loc))")
    }
    switch resolveExternalTarget(in: snapshot) {
    case .unique(let target):
        print(
            loc.t("Целевой внешний монитор: ", "Target external monitor: ")
                + "id=\(target.id) \(target.displayName(using: loc))")
    case .noExternal:
        print(loc.t("Целевой внешний монитор: не найден", "Target external monitor: not found"))
    case .ambiguous(let displays):
        print(
            loc.t(
                "Целевой внешний монитор: неоднозначно (найдено \(displays.count) внешних)",
                "Target external monitor: ambiguous (\(displays.count) external displays found)"
            ))
    }
}

func loadSettingsOutcome(_ store: FileStore, localization loc: Localization) -> Settings {
    switch store.loadSettings() {
    case .missing:
        return Settings()
    case .loaded(let settings, _):
        return settings
    case .corrupted(let message):
        print(
            loc.t(
                "Предупреждение: settings.json повреждён (\(message)); показаны значения по умолчанию.",
                "Warning: settings.json is corrupted (\(message)); showing defaults."
            ))
        return Settings()
    }
}

func loadStateOutcome(_ store: FileStore, localization loc: Localization) -> PersistedEngineState {
    switch store.loadState() {
    case .missing:
        return PersistedEngineState()
    case .loaded(let state, _):
        return state
    case .corrupted(let message):
        print(
            loc.t(
                "Предупреждение: state.json повреждён (\(message)); показано пустое состояние.",
                "Warning: state.json is corrupted (\(message)); showing an empty state."
            ))
        return PersistedEngineState()
    }
}

@MainActor
func printStatus(service: DisplayService, store: FileStore, detector: ExceptionDetector, localization loc: Localization)
{
    print(loc.t("Blackout — статус", "Blackout — status"))
    print(loc.t("Каталог данных: ", "Data directory: ") + store.directoryURL.path)
    print(
        loc.t("Механизм: ", "Mechanism: ") + (service.mechanismName ?? loc.t("не найден", "not found"))
            + loc.t(" из ", " from ") + (service.mechanismPath ?? "—"))
    if let error = service.mechanismError {
        print(loc.t("Ошибка механизма: ", "Mechanism error: ") + error)
    }
    let turnOnText =
        service.supportsProgrammaticEnable
        ? loc.t("API доступен", "API available")
        : loc.t("недоступно", "unavailable")
    print(loc.t("Программное включение: ", "Programmatic turn-on: ") + turnOnText)
    print("")
    printSnapshot(service.snapshot(), localization: loc)
    print("")

    let settings = loadSettingsOutcome(store, localization: loc)
    let state = loadStateOutcome(store, localization: loc)
    let onOff: (Bool) -> String = { $0 ? loc.t("вкл", "on") : loc.t("выкл", "off") }
    let idleText =
        settings.idleEnabled
        ? loc.t("вкл \(settings.idleTimeoutMinutes) мин", "on \(settings.idleTimeoutMinutes) min")
        : loc.t("выкл", "off")
    let nightText =
        settings.nightIdleEnabled
        ? loc.t("вкл \(settings.nightTimeoutMinutes) мин", "on \(settings.nightTimeoutMinutes) min")
        : loc.t("выкл", "off")
    print(
        loc.t("Настройки: ", "Settings: ")
            + loc.t("обычное бездействие", "ordinary idle") + "=" + idleText
            + ", " + loc.t("ночное", "night") + "=" + nightText
            + ", " + loc.t("расписание", "schedule") + "=" + onOff(settings.scheduleEnabled)
            + ", " + loc.t("автовключение", "auto-wake") + "=\(settings.autoWakeMode.rawValue)"
            + ", " + loc.t("язык", "language") + "=\(loc.language.rawValue)/\(settings.language.rawValue)")
    if let command = state.lastCommand {
        print(
            loc.t("Последняя команда: ", "Last command: ")
                + "\(command.action.verb(using: loc)) (\(command.reason.title(using: loc))) "
                + loc.t("в", "at") + " \(command.startedAt) — \(command.outcome.title(using: loc))")
    } else {
        print(loc.t("Последняя команда: не отправлялась", "Last command: none sent"))
    }
    if state.pauseIndefinitely {
        print(loc.t("Пауза автоматики: до ручного возобновления", "Automation pause: until resumed manually"))
    } else if let until = state.pauseUntil {
        print(loc.t("Пауза автоматики: до \(until)", "Automation pause: until \(until)"))
    }
    let ages = SystemActivityReader().ages()
    let agesFormat = loc.t(
        "Ввод: без ввода %.1f с, клавиатура %.1f с, мышь %.1f с",
        "Input: idle %.1f s, keyboard %.1f s, mouse %.1f s"
    )
    print(String(format: agesFormat, ages.input ?? -1, ages.key ?? -1, ages.mouse ?? -1))
    let exceptions = detector.detect(settings: settings)
    if exceptions.isEmpty {
        print(loc.t("Активные исключения бездействия: нет", "Active idle exceptions: none"))
    } else {
        print(loc.t("Активные исключения бездействия:", "Active idle exceptions:"))
        for exception in exceptions {
            print("  • \(exception.menuReason(using: loc))")
        }
    }
}

func printProbe(detector: ExceptionDetector, localization loc: Localization) {
    let ages = SystemActivityReader().ages()
    let agesFormat = loc.t(
        "Ввод: без ввода %.2f с, клавиатура %.2f с, мышь %.2f с",
        "Input: idle %.2f s, keyboard %.2f s, mouse %.2f s"
    )
    print(String(format: agesFormat, ages.input ?? -1, ages.key ?? -1, ages.mouse ?? -1))

    let assertions = PowerAssertionsReader.read()
    print("\n" + loc.t("Power assertions, связанные с дисплеем/вводом:", "Power assertions related to display/input:"))
    let relevant = assertions.filter { assertion in
        assertion.trueType.contains("Display") || assertion.assertType.contains("Display")
            || assertion.trueType == "UserIsActive"
    }
    for assertion in relevant {
        let name = loc.t("«\(assertion.assertName)»", "“\(assertion.assertName)”")
        print(
            "  pid=\(assertion.pid) \(assertion.processName) [\(assertion.bundleIdentifier ?? "?")] "
                + "type=\(assertion.assertType)/\(assertion.trueType) name=\(name)")
    }
    let video = VideoDetector.detect(in: assertions)
    let videoText =
        video.isEmpty
        ? loc.t("не обнаружено", "not detected")
        : video.map { $0.menuReason(using: loc) }.joined(separator: "; ")
    print(loc.t("Видео-детектор: ", "Video detector: ") + videoText)

    let audio = CoreAudioProcessReader.read()
    if CoreAudioProcessReader.isSupported {
        print(
            "\n"
                + loc.t(
                    "CoreAudio: процессы с активным микрофоном:", "CoreAudio: processes capturing microphone input:"))
        let inputs = audio.filter(\.isRunningInput)
        if inputs.isEmpty { print("  — " + loc.t("нет", "none")) }
        for process in inputs {
            let bundle = process.bundleIdentifier.isEmpty ? "?" : process.bundleIdentifier
            let app =
                CallDetector.matchingApp(for: process.bundleIdentifier)?.localizedName(using: loc)
                ?? loc.t("не в списке", "not in the list")
            print(
                "  pid=\(process.pid) bundle=\(bundle) input=\(process.isRunningInput) "
                    + "output=\(process.isRunningOutput) callDetector=\(app)")
        }
    } else {
        print(
            "\n"
                + loc.t(
                    "CoreAudio: список процессов недоступен в этой версии macOS (требуется macOS 14.4+).",
                    "CoreAudio: process list is unavailable on this macOS version (macOS 14.4+ required)."
                ))
    }
    let calls = CallDetector.detect(in: audio)
    let callsText =
        calls.isEmpty
        ? loc.t("не обнаружено", "not detected")
        : calls.map { $0.menuReason(using: loc) }.joined(separator: "; ")
    print(loc.t("Детектор активного микрофона (звонки): ", "Active microphone detector (calls): ") + callsText)

    let running = SelectedAppDetector.runningApps()
    let shares = ScreenShareDetector.detect(runningBundleIDs: Set(running.map(\.bundleIdentifier)))
    let sharesText =
        shares.isEmpty
        ? loc.t("не обнаружено", "not detected")
        : shares.map { $0.menuReason(using: loc) }.joined(separator: "; ")
    print("\n" + loc.t("Демонстрация экрана: ", "Screen sharing: ") + sharesText)
    let zoomHelper = running.filter { $0.bundleIdentifier.hasPrefix("us.zoom") }
    if !zoomHelper.isEmpty {
        let processes =
            zoomHelper
            .map { "\($0.name) [\($0.bundleIdentifier)]\($0.isActive ? " active" : "")" }
            .joined(separator: ", ")
        print("  " + loc.t("Процессы Zoom: ", "Zoom processes: ") + processes)
    }
}
