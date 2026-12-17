import BlackoutCore
import Foundation

/// Combined exception detector. All system probes are injected so the decision logic can be
/// tested with fixed observations, without touching real power assertions or audio devices.
public struct ExceptionDetector: Sendable {
    public typealias PowerAssertionsProvider = @Sendable () -> [PowerAssertion]
    public typealias AudioProcessesProvider = @Sendable () -> [CoreAudioProcess]
    public typealias RunningAppsProvider = @Sendable () -> [RunningAppInfo]

    private let powerAssertions: PowerAssertionsProvider
    private let audioProcesses: AudioProcessesProvider
    private let runningApps: RunningAppsProvider

    public init(
        powerAssertions: @escaping PowerAssertionsProvider = { PowerAssertionsReader.read() },
        audioProcesses: @escaping AudioProcessesProvider = { CoreAudioProcessReader.read() },
        runningApps: @escaping RunningAppsProvider = { SelectedAppDetector.runningApps() }
    ) {
        self.powerAssertions = powerAssertions
        self.audioProcesses = audioProcesses
        self.runningApps = runningApps
    }

    public func detect(settings: Settings) -> [IdleException] {
        var result: [IdleException] = []
        let needsRunningApps = settings.selectedAppsExceptionEnabled || settings.screenShareExceptionEnabled
        let running = needsRunningApps ? runningApps() : []

        if settings.selectedAppsExceptionEnabled {
            result.append(contentsOf: selectedAppExceptions(settings: settings, runningApps: running))
        }
        if settings.screenShareExceptionEnabled {
            result.append(
                contentsOf: ScreenShareDetector.detect(runningBundleIDs: Set(running.map(\.bundleIdentifier))))
        }
        if settings.videoExceptionEnabled {
            result.append(contentsOf: VideoDetector.detect(in: powerAssertions()))
        }
        if settings.callExceptionEnabled {
            result.append(contentsOf: CallDetector.detect(in: audioProcesses()))
        }
        return result
    }

    /// All raw observations for diagnostics, regardless of current settings toggles.
    public func diagnosticsSnapshot() -> (
        assertions: [PowerAssertion],
        audioProcesses: [CoreAudioProcess],
        runningBundles: Set<String>
    ) {
        let running = runningApps()
        return (
            powerAssertions(),
            audioProcesses(),
            Set(running.map(\.bundleIdentifier))
        )
    }
}
