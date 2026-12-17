import Foundation

/// Recovery state for the one external monitor Blackout is allowed to disconnect.
/// `unconfirmed` means a disable was staged or sent but not reliably resolved as done or failed;
/// such a target must never be discarded merely because the monitor is still listed as active.
public struct RecoveryState: Equatable, Sendable {
    public var target: DisplayDescriptor
    public var unconfirmed: Bool

    public init(target: DisplayDescriptor, unconfirmed: Bool) {
        self.target = target
        self.unconfirmed = unconfirmed
    }
}

/// Shared recovery lifecycle used by both the GUI engine and `blackoutctl`.
public enum RecoveryLifecycle {
    /// Stages a disable command: returns the pending recovery state, or nil when another
    /// monitor's unresolved recovery target must be protected from being overwritten.
    public static func stage(previous: RecoveryState?, target: DisplayDescriptor) -> RecoveryState? {
        guard canReplaceRecoveryTarget(existing: previous?.target, with: target) else { return nil }
        return RecoveryState(target: target, unconfirmed: true)
    }

    /// Updates the staged descriptor to the display ID resolved immediately before the syscall.
    public static func updateTarget(_ staged: RecoveryState?, actual: DisplayDescriptor) -> RecoveryState? {
        guard let staged, staged.target.isSameMonitor(as: actual) else { return staged }
        return RecoveryState(target: actual, unconfirmed: staged.unconfirmed)
    }

    /// Applies the outcome of a disable command. A failed command restores the previous recovery
    /// state; a confirmed or unconfirmed command records the actually executed target.
    public static func afterDisable(
        previous: RecoveryState?,
        staged: RecoveryState,
        outcome: CommandOutcome
    ) -> RecoveryState? {
        switch outcome {
        case .confirmed:
            return RecoveryState(target: staged.target, unconfirmed: false)
        case .sentUnconfirmed:
            return RecoveryState(target: staged.target, unconfirmed: true)
        case .failed:
            return previous
        }
    }

    /// Reconciles recovery state with a reliable display observation.
    /// - Active target with a confirmed turn-off: the monitor came back, clear recovery.
    /// - Active target with an unconfirmed turn-off: keep recovery (late disconnect is possible).
    /// - No external monitor: the turn-off is observed and the unconfirmed flag is resolved.
    /// - Unreliable, ambiguous or another-monitor snapshot: keep state unchanged.
    public static func afterObservation(
        _ state: RecoveryState?,
        snapshot: DisplaySnapshot
    ) -> RecoveryState? {
        guard let state, snapshot.isReliable else { return state }
        switch resolveExternalTarget(in: snapshot) {
        case .unique(let active) where active.isSameMonitor(as: state.target):
            return state.unconfirmed ? state : nil
        case .noExternal:
            guard state.unconfirmed else { return state }
            return RecoveryState(target: state.target, unconfirmed: false)
        case .unique, .ambiguous:
            return state
        }
    }
}

extension PersistedEngineState {
    public var recoveryState: RecoveryState? {
        get {
            softwareDisabledTarget.map { RecoveryState(target: $0, unconfirmed: recoveryUnconfirmed) }
        }
        set {
            softwareDisabledTarget = newValue?.target
            recoveryUnconfirmed = newValue?.unconfirmed ?? false
        }
    }
}

/// Persisted recovery target written by `blackoutctl` before a destructive operation.
public struct HardwareTestState: Codable, Equatable, Sendable {
    public var target: DisplayDescriptor
    public var disabledAt: Date
    /// Missing in legacy files written before the flag existed. Such a record is treated as
    /// unconfirmed (true) because its confirmation state cannot be proven.
    public var unconfirmed: Bool

    public init(target: DisplayDescriptor, disabledAt: Date, unconfirmed: Bool = false) {
        self.target = target
        self.disabledAt = disabledAt
        self.unconfirmed = unconfirmed
    }

    public init(recovery: RecoveryState, disabledAt: Date) {
        self.target = recovery.target
        self.disabledAt = disabledAt
        self.unconfirmed = recovery.unconfirmed
    }

    public var recoveryState: RecoveryState {
        RecoveryState(target: target, unconfirmed: unconfirmed)
    }

    private enum CodingKeys: String, CodingKey {
        case target, disabledAt, unconfirmed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        target = try container.decode(DisplayDescriptor.self, forKey: .target)
        disabledAt = try container.decode(Date.self, forKey: .disabledAt)
        unconfirmed = try container.decodeIfPresent(Bool.self, forKey: .unconfirmed) ?? true
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(target, forKey: .target)
        try container.encode(disabledAt, forKey: .disabledAt)
        try container.encode(unconfirmed, forKey: .unconfirmed)
    }
}
