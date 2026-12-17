import AppKit
import BlackoutCore
import CoreGraphics
import Foundation

public enum DisplayCallResult: Equatable, Sendable {
    case success
    case failure(String)
}

/// Real display access for this Mac.
///
/// Disconnect/reconnect uses the private SkyLight function `SLSConfigureDisplayEnabled`
/// (CoreGraphics fallback name: `CGSConfigureDisplayEnabled`) inside the public
/// `CGBeginDisplayConfiguration` / `CGCompleteDisplayConfiguration(.forSession)` transaction.
/// The symbol is resolved dynamically; the app never links against a private SDK symbol.
///
/// All access stays on the main actor because display snapshots use `NSScreen` for names.
/// Confirmation waits are asynchronous, so the UI run loop is never blocked while polling.
@MainActor
public final class DisplayService {
    public typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> Int32

    public let configureEnabled: ConfigureEnabledFn?
    public let mechanismName: String?
    public let mechanismPath: String?
    /// Raw technical details about a missing symbol (system/dlerror text, never localized).
    public let mechanismError: String?

    public init() {
        let candidates: [(String, String)] = [
            ("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", "SLSConfigureDisplayEnabled"),
            ("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "CGSConfigureDisplayEnabled"),
        ]
        var foundFunction: ConfigureEnabledFn?
        var foundName: String?
        var foundPath: String?
        var errors: [String] = []

        for (path, symbol) in candidates {
            guard let handle = dlopen(path, RTLD_LAZY) else {
                let message = dlerror().map { String(cString: $0) } ?? "dlopen failed"
                errors.append("\(path): \(message)")
                continue
            }
            if let pointer = dlsym(handle, symbol) {
                foundFunction = unsafeBitCast(pointer, to: ConfigureEnabledFn.self)
                foundName = symbol
                foundPath = path
                break
            } else {
                let message = dlerror().map { String(cString: $0) } ?? "symbol not found"
                errors.append("\(symbol): \(message)")
            }
        }

        self.configureEnabled = foundFunction
        self.mechanismName = foundName
        self.mechanismPath = foundPath
        self.mechanismError = foundFunction == nil ? errors.joined(separator: "; ") : nil
    }

    /// True when the system exposes the private enable/disable disconnection API.
    public var supportsProgrammaticEnable: Bool { configureEnabled != nil }

    // MARK: - Enumeration

    private func displayIDsResult(online: Bool) -> (ids: [CGDirectDisplayID], error: String?) {
        let name = online ? "CGGetOnlineDisplayList" : "CGGetActiveDisplayList"
        var count: UInt32 = 0
        let firstError =
            online
            ? CGGetOnlineDisplayList(0, nil, &count)
            : CGGetActiveDisplayList(0, nil, &count)
        guard firstError == .success else { return ([], "\(name): \(firstError.rawValue)") }
        guard count > 0 else { return ([], nil) }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        var actual: UInt32 = 0
        let secondError =
            online
            ? CGGetOnlineDisplayList(count, &ids, &actual)
            : CGGetActiveDisplayList(count, &ids, &actual)
        guard secondError == .success else { return ([], "\(name): \(secondError.rawValue)") }
        return (Array(ids.prefix(Int(actual))), nil)
    }

    public func displayIDs(online: Bool) -> [CGDirectDisplayID] {
        displayIDsResult(online: online).ids
    }

    public func activeDisplayIDs() -> [CGDirectDisplayID] { displayIDs(online: false) }
    public func onlineDisplayIDs() -> [CGDirectDisplayID] { displayIDs(online: true) }

    public func snapshot() -> DisplaySnapshot {
        let activeResult = displayIDsResult(online: false)
        let onlineResult = displayIDsResult(online: true)
        let activeIDs = activeResult.ids
        let onlineIDs = onlineResult.ids
        var errors: [String] = []
        if let error = activeResult.error { errors.append(error) }
        if let error = onlineResult.error { errors.append(error) }

        // NSScreen can lag for a fraction of a second after a reconfiguration; it is only
        // used for human-readable names, never for identity, targeting or confirmation.
        var screenNames: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                let name = screen.localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    screenNames[CGDirectDisplayID(number.uint32Value)] = name
                }
            }
        }

        var descriptors: [CGDirectDisplayID: DisplayDescriptor] = [:]
        for id in Set(activeIDs).union(onlineIDs) {
            descriptors[id] = makeDescriptor(id: id, screenName: screenNames[id] ?? "")
        }

        let active = activeIDs.compactMap { descriptors[$0] }
        let online = Array(Set(activeIDs).union(onlineIDs)).sorted().compactMap { descriptors[$0] }
        return DisplaySnapshot(
            active: active,
            online: online,
            observationError: errors.isEmpty ? nil : errors.joined(separator: "; ")
        )
    }

    private func makeDescriptor(id: CGDirectDisplayID, screenName: String) -> DisplayDescriptor {
        let vendor = CGDisplayVendorNumber(id)
        let model = CGDisplayModelNumber(id)
        let uuid = uuidString(for: id)
        let isFallbackVirtual =
            (vendor == DisplayDescriptor.virtualVendorID && model == DisplayDescriptor.virtualModelID)
            || (screenName.isEmpty && uuid == DisplayDescriptor.fallbackVirtualUUID)
        return DisplayDescriptor(
            id: id,
            uuid: uuid,
            vendorID: vendor,
            modelID: model,
            serialNumber: CGDisplaySerialNumber(id),
            name: screenName,
            isBuiltin: CGDisplayIsBuiltin(id) != 0,
            isVirtual: isFallbackVirtual,
            isMain: CGDisplayIsMain(id) != 0,
            width: Int(CGDisplayPixelsWide(id)),
            height: Int(CGDisplayPixelsHigh(id))
        )
    }

    public func uuidString(for id: CGDirectDisplayID) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return "" }
        return (CFUUIDCreateString(nil, uuid) as String?)?.uppercased() ?? ""
    }

    // MARK: - Low-level transaction

    public func setEnabled(_ id: CGDirectDisplayID, enabled: Bool) -> DisplayCallResult {
        guard let configureEnabled else {
            return .failure(CommandIssue.apiUnavailable)
        }
        var configuration: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&configuration)
        guard begin == .success, let configuration else {
            return .failure(CommandIssue.beginFailed(begin.rawValue))
        }
        let configureError = configureEnabled(configuration, id, enabled)
        guard configureError == 0 else {
            _ = CGCancelDisplayConfiguration(configuration)
            return .failure(CommandIssue.configureReturned(mechanismName ?? "ConfigureDisplayEnabled", configureError))
        }
        let complete = CGCompleteDisplayConfiguration(configuration, .forSession)
        guard complete == .success else {
            return .failure(CommandIssue.completeFailed(complete.rawValue))
        }
        return .success
    }

    // MARK: - Confirmed high-level operations

    /// Disables the specified monitor and verifies that it disappeared from the active list.
    public typealias DisablePreparation = (DisplayDescriptor) throws -> Void

    public func disableAndConfirm(
        target: DisplayDescriptor,
        timeout: TimeInterval = 2.0,
        beforeDisable: DisablePreparation? = nil
    ) async -> (outcome: CommandOutcome, snapshotAfter: DisplaySnapshot) {
        let before = snapshot()
        let currentTarget: DisplayDescriptor
        switch resolveDisableTarget(matching: target, in: before) {
        case .failed(let issue):
            return (.failed(issue), before)
        case .ready(let resolved):
            currentTarget = resolved
        }
        if let beforeDisable {
            do {
                try beforeDisable(currentTarget)
            } catch {
                return (.failed(CommandIssue.recoveryStateSaveFailed), before)
            }
        }
        let call = setEnabled(currentTarget.id, enabled: false)
        if case .failure(let message) = call {
            return (.failed(message), snapshot())
        }

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(timeout))
        var current = snapshot()
        while true {
            guard current.isReliable else {
                let detail = current.observationError ?? "unknown"
                return (.sentUnconfirmed(CommandIssue.displayObservationFailed(detail)), current)
            }
            if !current.active.contains(where: { $0.isSameMonitor(as: currentTarget) }) {
                return (.confirmed, current)
            }
            if clock.now >= deadline { break }
            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                break
            }
            current = snapshot()
        }
        guard current.isReliable else {
            let detail = current.observationError ?? "unknown"
            return (.sentUnconfirmed(CommandIssue.displayObservationFailed(detail)), current)
        }
        return (.sentUnconfirmed(CommandIssue.displayStillActive), current)
    }

    /// Re-enables a previously disabled monitor and verifies that the same monitor (by identity)
    /// became active. If the stored display ID is now used by another display, nothing is sent.
    public func enableAndConfirm(
        target: DisplayDescriptor,
        timeout: TimeInterval = 2.0
    ) async -> (outcome: CommandOutcome, snapshotAfter: DisplaySnapshot) {
        let before = snapshot()
        guard before.isReliable else {
            let detail = before.observationError ?? "unknown"
            return (.failed(CommandIssue.displayObservationFailed(detail)), before)
        }
        if before.active.contains(where: { $0.isSameMonitor(as: target) }) {
            // Monitor already came back (for example after a cable replug): no command needed.
            return (.confirmed, before)
        }
        let enableID = before.online.first(where: { $0.isSameMonitor(as: target) })?.id ?? target.id
        if before.online.contains(where: { $0.id == enableID && !$0.isSameMonitor(as: target) }) {
            return (.failed(CommandIssue.displayIDTaken(enableID)), before)
        }
        let call = setEnabled(enableID, enabled: true)
        if case .failure(let message) = call {
            return (.failed(message), snapshot())
        }

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(timeout))
        var current = snapshot()
        while true {
            guard current.isReliable else {
                let detail = current.observationError ?? "unknown"
                return (.sentUnconfirmed(CommandIssue.displayObservationFailed(detail)), current)
            }
            let isActive = current.active.contains { $0.isSameMonitor(as: target) }
            if isActive {
                return (.confirmed, current)
            }
            if clock.now >= deadline { break }
            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                break
            }
            current = snapshot()
        }
        guard current.isReliable else {
            let detail = current.observationError ?? "unknown"
            return (.sentUnconfirmed(CommandIssue.displayObservationFailed(detail)), current)
        }
        return (.sentUnconfirmed(CommandIssue.displayNotAppeared), current)
    }
}
