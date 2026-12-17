import AppKit
import BlackoutCore
import BlackoutPresentation
import BlackoutSystem
import Combine

/// Coordinates settings, the rules engine, polling, command execution and windows.
/// All UI-facing work is main-actor isolated; blocking waits live in async DisplayService calls.
@MainActor
final class AppController: ObservableObject {
    let store: FileStore
    let logger: FileLogger
    let displayService: DisplayService
    let activityReader: SystemActivityReader
    let detector: ExceptionDetector
    let hotKeys: HotKeyManager
    let launchManager: LaunchAtLoginManager
    let executor: CommandExecutor

    @Published var settings: Settings {
        didSet {
            if isApplyingSettingsRevert { return }
            if settings != oldValue {
                settingsChanged(from: oldValue)
            }
        }
    }
    @Published var localization: Localization
    @Published var launchAtLoginEnabled: Bool
    @Published var hotKeyRegistrationError: String?
    @Published var notice: String?

    var engine: RulesEngine
    var lastSnapshot: DisplaySnapshot = .empty
    var lastActivity = ActivitySnapshot()
    var lastRawExceptions: [IdleException] = []
    var lastTickDate = Date.distantPast

    var noticeUntil: Date?
    var savedPersistedState: PersistedEngineState
    private var timer: Timer?
    private var activityToken: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var displayCallbackBox: DisplayCallbackBox?
    private var displayCallbackRegistered = false
    var isPolling = false
    private var fastPollScheduled = false
    var isStarted = false
    var isApplyingSettingsRevert = false
    var pendingCommandCount = 0
    var lastCommandTask: Task<Void, Never>?
    var launchAtLoginTask: Task<Void, Never>?
    var settingsWindowController: SettingsWindowController?
    var diagnosticsWindowController: DiagnosticsWindowController?

    /// Called on the main thread when status shown in the menu bar may have changed.
    var onStateChanged: (() -> Void)?

    init(launchManager: LaunchAtLoginManager = .shared) {
        let store = FileStore()
        let logger = FileLogger(fileURL: store.logURL)
        var startupMessages: [String] = []

        let loadedSettings: Settings
        switch store.loadSettings() {
        case .missing:
            loadedSettings = Settings()
        case .loaded(let value, let issues):
            loadedSettings = value
            startupMessages.append(contentsOf: issues.map { "SETTINGS decode issue: \($0)" })
        case .corrupted(let message):
            let backup = store.quarantine(store.settingsURL)
            startupMessages.append("SETTINGS corrupted: \(message); backup=\(backup?.lastPathComponent ?? "failed")")
            loadedSettings = Settings()
        }

        let loadedState: PersistedEngineState
        switch store.loadState() {
        case .missing:
            loadedState = PersistedEngineState()
        case .loaded(let value, let issues):
            loadedState = value
            startupMessages.append(contentsOf: issues.map { "STATE decode issue: \($0)" })
        case .corrupted(let message):
            let backup = store.quarantine(store.stateURL)
            startupMessages.append("STATE corrupted: \(message); backup=\(backup?.lastPathComponent ?? "failed")")
            loadedState = PersistedEngineState()
        }

        self.store = store
        self.logger = logger
        self.localization = Localization(
            preference: loadedSettings.language, preferredLanguages: Locale.preferredLanguages)
        self.displayService = DisplayService()
        self.activityReader = SystemActivityReader()
        self.detector = ExceptionDetector()
        self.hotKeys = HotKeyManager()
        self.launchManager = launchManager
        self.executor = CommandExecutor(displayService: displayService, logger: logger)
        self.settings = loadedSettings
        self.engine = RulesEngine(settings: loadedSettings, persisted: loadedState, now: Date())
        self.savedPersistedState = loadedState
        self.launchAtLoginEnabled = launchManager.isEnabled

        for message in startupMessages {
            logger.log(message)
        }
    }

    // MARK: - Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true

        // Keeps the 1-second timer responsive while the display is disconnected, but explicitly
        // allows normal idle system sleep: the app never promises to keep the Mac awake.
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [
                .userInitiatedAllowingIdleSystemSleep, .suddenTerminationDisabled, .automaticTerminationDisabled,
            ],
            reason: "Blackout rule scheduler; system sleep is allowed"
        )

        registerHotKeys()

        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                _ = MainActor.assumeIsolated {
                    self?.handleSystemWake()
                }
            })
        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                _ = MainActor.assumeIsolated {
                    self?.logger.log("SYSTEM will sleep")
                }
            })

        if !displayCallbackRegistered {
            let box = DisplayCallbackBox(controller: self)
            let callbackError = CGDisplayRegisterReconfigurationCallback(
                blackoutDisplayReconfigurationCallback,
                Unmanaged.passUnretained(box).toOpaque()
            )
            if callbackError == .success {
                displayCallbackBox = box
                displayCallbackRegistered = true
            } else {
                logger.log("ERROR display callback registration: \(callbackError.rawValue)")
            }
        }

        logger.log(
            "APP start pid=\(getpid()) version=\(appVersion) "
                + "mechanism=\(displayService.mechanismName ?? "none") data=\(store.directoryURL.path)"
        )
        pollNow(reason: "launch")
        scheduleNextTimer()

        Task { [weak self] in
            await self?.refreshLaunchAgentPathIfNeeded()
        }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        fastPollScheduled = false
        timer?.invalidate()
        timer = nil
        lastCommandTask?.cancel()
        lastCommandTask = nil
        launchAtLoginTask?.cancel()
        launchAtLoginTask = nil
        if displayCallbackRegistered, let box = displayCallbackBox {
            CGDisplayRemoveReconfigurationCallback(
                blackoutDisplayReconfigurationCallback,
                Unmanaged.passUnretained(box).toOpaque()
            )
            displayCallbackRegistered = false
            displayCallbackBox = nil
        }
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        if let activityToken {
            ProcessInfo.processInfo.endActivity(activityToken)
            self.activityToken = nil
        }
        hotKeys.shutdown()
        logger.log("APP stop")
    }

    private func handleSystemWake() {
        let now = Date()
        logger.log("SYSTEM did wake")
        engine.handleWake(at: now)
        pollNow(reason: "wake")
    }

    /// Chooses a polling cadence that matches current work: fast near commands and active
    /// automation, slow when no automatic rules are enabled. Display reconfiguration callbacks
    /// and the menu still trigger an immediate poll whenever needed.
    private func nextPollInterval() -> TimeInterval {
        if isExecutingCommand { return 0.5 }
        if engine.pauseStatus(at: Date()) != .none { return 5.0 }
        if settings.hasAnyAutomaticRule || engine.autoWakeEligible { return 1.0 }
        return 5.0
    }

    func scheduleNextTimer() {
        timer?.invalidate()
        timer = nil
        guard isStarted else { return }
        let interval = nextPollInterval()
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isStarted else { return }
                self.timer = nil
                self.pollNow(reason: "timer")
                self.scheduleNextTimer()
            }
        }
        timer.tolerance = min(0.1, interval * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func rescheduleTimerIfStarted() {
        guard isStarted else { return }
        scheduleNextTimer()
    }

    fileprivate func scheduleFastPoll() {
        guard isStarted, !fastPollScheduled else { return }
        fastPollScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.fastPollScheduled = false
                guard self.isStarted else { return }
                self.pollNow(reason: "display-change")
            }
        }
    }

}

/// Carries a weak controller reference across the C callback boundary. The box itself is kept
/// alive by `AppController`, and `controller` is only read back on the main actor.
private final class DisplayCallbackBox: @unchecked Sendable {
    weak var controller: AppController?

    init(controller: AppController) {
        self.controller = controller
    }
}

private func blackoutDisplayReconfigurationCallback(
    displayID: CGDirectDisplayID,
    flags: CGDisplayChangeSummaryFlags,
    userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo else { return }
    let box = Unmanaged<DisplayCallbackBox>.fromOpaque(userInfo).takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            box.controller?.scheduleFastPoll()
        }
    }
}
