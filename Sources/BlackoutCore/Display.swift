import Foundation

// MARK: - Displays

public struct DisplayDescriptor: Codable, Equatable, Hashable, Sendable {
    public var id: UInt32
    public var uuid: String
    public var vendorID: UInt32
    public var modelID: UInt32
    public var serialNumber: UInt32
    public var name: String
    public var isBuiltin: Bool
    public var isVirtual: Bool
    public var isMain: Bool
    public var width: Int
    public var height: Int

    public init(
        id: UInt32,
        uuid: String = "",
        vendorID: UInt32 = 0,
        modelID: UInt32 = 0,
        serialNumber: UInt32 = 0,
        name: String = "",
        isBuiltin: Bool = false,
        isVirtual: Bool = false,
        isMain: Bool = false,
        width: Int = 0,
        height: Int = 0
    ) {
        self.id = id
        self.uuid = uuid
        self.vendorID = vendorID
        self.modelID = modelID
        self.serialNumber = serialNumber
        self.name = name
        self.isBuiltin = isBuiltin
        self.isVirtual = isVirtual
        self.isMain = isMain
        self.width = width
        self.height = height
    }

    /// macOS creates a fallback virtual display (vendor "unkn", model "virt", empty name)
    /// when the last physical display is disconnected by the window server.
    public static let virtualVendorID: UInt32 = 0x756e_6b6e  // 'unkn'
    public static let virtualModelID: UInt32 = 0x7669_7274  // 'virt'
    public static let fallbackVirtualUUID = "CEC19168-CD54-4C01-8B9B-232E436BFCE2"

    public var isUsableExternal: Bool { !isBuiltin && !isVirtual }

    /// Language-neutral name for technical logs.
    public var technicalName: String { name.isEmpty ? "monitor \(id)" : name }

    public func displayName(using localization: Localization) -> String {
        name.isEmpty ? localization.t("монитор \(id)", "monitor \(id)") : name
    }

    /// Stable-ish identity comparison used to find the same monitor after reconnecting.
    /// The transient CGDirectDisplayID is deliberately not the primary key.
    public func matchesIdentity(_ other: DisplayDescriptor) -> Bool {
        if !uuid.isEmpty, !other.uuid.isEmpty {
            if uuid == other.uuid { return true }
            // Different stable UUIDs: accept only a matching model with a known, equal serial number.
            return vendorID == other.vendorID && modelID == other.modelID
                && serialNumber != 0 && serialNumber == other.serialNumber
        }
        guard vendorID == other.vendorID, modelID == other.modelID else { return false }
        if serialNumber != 0 || other.serialNumber != 0 {
            return serialNumber == other.serialNumber
        }
        if !name.isEmpty, !other.name.isEmpty {
            return name == other.name
        }
        return false
    }

    /// Compares an observed display with a stored target. Identity (UUID, then vendor/model/serial)
    /// is authoritative; the transient CGDirectDisplayID is only a fallback for anonymous descriptors.
    public func isSameMonitor(as target: DisplayDescriptor) -> Bool {
        if matchesIdentity(target) { return true }
        let selfHasStableIdentity = !uuid.isEmpty || vendorID != 0 || modelID != 0
        let targetHasStableIdentity = !target.uuid.isEmpty || target.vendorID != 0 || target.modelID != 0
        // The transient display ID is only a fallback when both descriptors are anonymous,
        // so the comparison is symmetric and usable in either direction.
        return !selfHasStableIdentity && !targetHasStableIdentity && id == target.id
    }
}

public struct DisplaySnapshot: Equatable, Sendable {
    public var active: [DisplayDescriptor]
    public var online: [DisplayDescriptor]
    /// Set when CoreGraphics could not enumerate displays. An unreliable snapshot must never
    /// be interpreted as "the monitor disappeared" or as a reason to change display state.
    public var observationError: String?

    public var isReliable: Bool { observationError == nil }

    public init(
        active: [DisplayDescriptor] = [],
        online: [DisplayDescriptor] = [],
        observationError: String? = nil
    ) {
        self.active = active
        self.online = online
        self.observationError = observationError
    }

    public static let empty = DisplaySnapshot()

    public var activeUsableExternals: [DisplayDescriptor] {
        active.filter(\.isUsableExternal)
    }
}

public enum TargetResolution: Equatable, Sendable {
    case unique(DisplayDescriptor)
    case noExternal
    case ambiguous([DisplayDescriptor])
}

public enum DisableTargetResolution: Equatable, Sendable {
    case ready(DisplayDescriptor)
    case failed(String)
}

/// Resolves the actual display descriptor to disable, re-checking reliability, uniqueness and
/// identity immediately before the system command.
public func resolveDisableTarget(
    matching target: DisplayDescriptor,
    in snapshot: DisplaySnapshot
) -> DisableTargetResolution {
    guard snapshot.isReliable else {
        return .failed(CommandIssue.displayObservationFailed(snapshot.observationError ?? "unknown"))
    }
    switch resolveExternalTarget(in: snapshot) {
    case .ambiguous(let displays):
        return .failed(CommandIssue.displayAmbiguous(displays.count))
    case .noExternal:
        return .failed(CommandIssue.displayNotFound)
    case .unique(let active):
        guard active.isSameMonitor(as: target) else {
            return .failed(CommandIssue.displayChanged)
        }
        return .ready(active)
    }
}

/// An unresolved recovery target may only be replaced by another command for the same monitor.
public func canReplaceRecoveryTarget(existing: DisplayDescriptor?, with target: DisplayDescriptor) -> Bool {
    guard let existing else { return true }
    return existing.isSameMonitor(as: target)
}

/// The app manages exactly one external monitor. With zero or several external monitors it refuses to guess.
public func resolveExternalTarget(in snapshot: DisplaySnapshot) -> TargetResolution {
    let externals = snapshot.activeUsableExternals
    if externals.isEmpty { return .noExternal }
    if externals.count == 1 { return .unique(externals[0]) }
    return .ambiguous(externals)
}
