import Foundation

public enum LaunchAtLoginError: Error, Equatable, Sendable, LocalizedError {
    case bootoutFailed(status: Int32)
    case bootoutFailedAndRestoreFailed(status: Int32)

    public var errorDescription: String? {
        switch self {
        case .bootoutFailed(let status):
            return "launchctl bootout failed (status \(status))"
        case .bootoutFailedAndRestoreFailed(let status):
            return "launchctl bootout failed (status \(status)); could not restore agent plist"
        }
    }
}

public typealias ProcessRunner = @Sendable (_ executable: String, _ arguments: [String]) async -> Int32

/// User-controlled launch at login through a per-user LaunchAgent.
/// No privileged helper or special entitlement is needed, and the setting can be removed
/// both from the app and from System Settings > General > Login Items.
public final class LaunchAtLoginManager: @unchecked Sendable {
    public static let shared = LaunchAtLoginManager()
    public let label = "local.monitorblackout.loginitem"
    public let launchAgentsDirectory: URL
    private let executablePathOverride: String?
    private let runner: ProcessRunner

    public init(
        launchAgentsDirectory: URL? = nil,
        executablePath: String? = nil,
        runner: @escaping ProcessRunner = LaunchAtLoginManager.runSystemProcess
    ) {
        self.launchAgentsDirectory =
            launchAgentsDirectory
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                "Library/LaunchAgents", isDirectory: true)
        self.executablePathOverride = executablePath
        self.runner = runner
    }

    public var plistURL: URL {
        launchAgentsDirectory.appendingPathComponent("\(label).plist")
    }

    public var currentExecutablePath: String {
        if let executablePathOverride { return executablePathOverride }
        return Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? CommandLine.arguments[0]
    }

    /// Enabled only when a valid LaunchAgent plist with our label and executable exists.
    public var isEnabled: Bool {
        configuredExecutablePath != nil
    }

    public var configuredExecutablePath: String? {
        guard let data = try? Data(contentsOf: plistURL),
            let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                as? [String: Any],
            let plistLabel = plist["Label"] as? String, plistLabel == label,
            let arguments = plist["ProgramArguments"] as? [String], !arguments.isEmpty
        else { return nil }
        return arguments[0]
    }

    public func setEnabled(_ enabled: Bool) async throws {
        if enabled {
            try enable()
        } else {
            try await disable()
        }
    }

    /// If the app bundle was moved after the user enabled launch at login, point the agent at
    /// the current executable so the checkbox keeps matching reality.
    /// Returns true when the plist was rewritten.
    @discardableResult
    public func refreshPathIfNeeded() async throws -> Bool {
        guard isEnabled, let configured = configuredExecutablePath, configured != currentExecutablePath else {
            return false
        }
        try enable()
        return true
    }

    private func enable() throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: launchAgentsDirectory, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [currentExecutablePath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL, options: .atomic)
    }

    private func disable() async throws {
        let fileManager = FileManager.default
        let existingData = try? Data(contentsOf: plistURL)
        if fileManager.fileExists(atPath: plistURL.path) {
            // Remove the agent file first: if bootout terminates this very process (when the app
            // was launched by this agent), launch-at-login must already be disabled on disk.
            try fileManager.removeItem(at: plistURL)
        }
        let status = await runner("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
        // launchctl returns 3 when the job is not loaded; removing the plist is still valid.
        guard status == 0 || status == 3 else {
            if let existingData {
                do {
                    try existingData.write(to: plistURL, options: .atomic)
                } catch {
                    throw LaunchAtLoginError.bootoutFailedAndRestoreFailed(status: status)
                }
            }
            throw LaunchAtLoginError.bootoutFailed(status: status)
        }
    }

    public static func runSystemProcess(_ executable: String, _ arguments: [String]) async -> Int32 {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: -1)
            }
        }
    }
}
