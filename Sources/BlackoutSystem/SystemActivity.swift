import BlackoutCore
import CoreGraphics
import Foundation

/// Ages of the last user input events, in seconds before "now".
public struct ActivityAges: Equatable, Sendable {
    public var input: TimeInterval?
    public var key: TimeInterval?
    public var mouse: TimeInterval?

    public init(input: TimeInterval? = nil, key: TimeInterval? = nil, mouse: TimeInterval? = nil) {
        self.input = input
        self.key = key
        self.mouse = mouse
    }
}

/// Reads input timestamps from CoreGraphics without requesting Accessibility or Input Monitoring.
/// `secondsSinceLastEventType` is available for the combined session state.
public struct SystemActivityReader: Sendable {
    public init() {}

    /// CGEventType value that asks for the last event of any type.
    private static let anyInputEventType = CGEventType(rawValue: 0xFFFF_FFFF)!
    private static let keyEventTypes: [CGEventType] = [.keyDown, .flagsChanged]
    private static let mouseEventTypes: [CGEventType] = [
        .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel,
    ]

    public func ages() -> ActivityAges {
        let input = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInputEventType)
        let key = Self.keyEventTypes
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min()
        let mouse = Self.mouseEventTypes
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min()
        return ActivityAges(input: input, key: key, mouse: mouse)
    }

    public func read(now: Date = Date()) -> ActivitySnapshot {
        let ages = ages()
        return ActivitySnapshot(
            lastInputAt: Self.timestamp(now: now, seconds: ages.input),
            lastKeyAt: Self.timestamp(now: now, seconds: ages.key),
            lastMouseAt: Self.timestamp(now: now, seconds: ages.mouse)
        )
    }

    private static func timestamp(now: Date, seconds: TimeInterval?) -> Date? {
        guard let seconds, seconds.isFinite, seconds >= 0, seconds < 10 * 365 * 24 * 60 * 60 else { return nil }
        return now.addingTimeInterval(-seconds)
    }
}
