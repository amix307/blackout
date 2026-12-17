import CoreAudio
import Foundation

public struct CoreAudioProcess: Equatable, Sendable {
    public var objectID: UInt32
    public var pid: Int32
    public var bundleIdentifier: String
    public var isRunning: Bool
    public var isRunningInput: Bool
    public var isRunningOutput: Bool

    public init(
        objectID: UInt32,
        pid: Int32,
        bundleIdentifier: String,
        isRunning: Bool,
        isRunningInput: Bool,
        isRunningOutput: Bool
    ) {
        self.objectID = objectID
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.isRunning = isRunning
        self.isRunningInput = isRunningInput
        self.isRunningOutput = isRunningOutput
    }
}

private func audioObjectUInt32(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
    var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value)
    return status == noErr ? value : nil
}

private func audioObjectPID(_ objectID: AudioObjectID) -> Int32? {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioProcessPropertyPID,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var value: Int32 = -1
    var size = UInt32(MemoryLayout<Int32>.size)
    let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value)
    return status == noErr ? value : nil
}

private func audioObjectString(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
    var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value)
    guard status == noErr, let string = value?.takeRetainedValue() else { return "" }
    return string as String
}

public enum CoreAudioProcessReader {
    /// Process-object enumeration is available starting with macOS 14.4.
    public static var isSupported: Bool {
        if #available(macOS 14.4, *) { return true }
        return false
    }

    /// Enumerates CoreAudio process objects (macOS 14.4+). No microphone permission is requested:
    /// the app only reads which processes are currently capturing input, not audio content.
    public static func read() -> [CoreAudioProcess] {
        guard isSupported else { return [] }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var objects = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &objects) == noErr else {
            return []
        }
        return objects.map { objectID in
            CoreAudioProcess(
                objectID: objectID,
                pid: audioObjectPID(objectID) ?? -1,
                bundleIdentifier: audioObjectString(objectID, kAudioProcessPropertyBundleID),
                isRunning: (audioObjectUInt32(objectID, kAudioProcessPropertyIsRunning) ?? 0) != 0,
                isRunningInput: (audioObjectUInt32(objectID, kAudioProcessPropertyIsRunningInput) ?? 0) != 0,
                isRunningOutput: (audioObjectUInt32(objectID, kAudioProcessPropertyIsRunningOutput) ?? 0) != 0
            )
        }
    }
}
