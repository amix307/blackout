import Foundation

/// Outcome of reading a JSON file from disk. Missing and corrupted files are distinct so the
/// caller can choose a safe default, log the problem, and quarantine the damaged file.
public enum LoadResult<Value: Sendable>: Sendable {
    case missing
    case loaded(Value, issues: [String])
    case corrupted(message: String)
}

extension LoadResult: Equatable where Value: Equatable {}

public enum JSONCoding {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return encoder
    }

    public static func makeDecoder(issues: DecodeIssues? = nil) -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        if let issues {
            decoder.userInfo[StorageCoding.decodeIssuesKey] = issues
        }
        return decoder
    }
}

public final class FileStore: Sendable {
    public let directoryURL: URL

    public var settingsURL: URL { directoryURL.appendingPathComponent("settings.json") }
    public var stateURL: URL { directoryURL.appendingPathComponent("state.json") }
    public var logURL: URL { directoryURL.appendingPathComponent("blackout.log") }
    public var hardwareTestURL: URL { directoryURL.appendingPathComponent("hardware-test.json") }

    public init(directoryURL: URL? = nil) {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else if let override = ProcessInfo.processInfo.environment["BLACKOUT_DATA_DIR"], !override.isEmpty {
            self.directoryURL = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let appSupport =
                FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(
                    "Library/Application Support", isDirectory: true)
            self.directoryURL = appSupport.appendingPathComponent("MonitorBlackout", isDirectory: true)
        }
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    public func loadSettings() -> LoadResult<Settings> {
        load(Settings.self, from: settingsURL)
    }

    public func saveSettings(_ settings: Settings) throws {
        try ensureDirectory()
        let data = try JSONCoding.makeEncoder().encode(settings)
        try data.write(to: settingsURL, options: .atomic)
    }

    public func loadState() -> LoadResult<PersistedEngineState> {
        load(PersistedEngineState.self, from: stateURL)
    }

    public func saveState(_ state: PersistedEngineState) throws {
        try ensureDirectory()
        let data = try JSONCoding.makeEncoder().encode(state)
        try data.write(to: stateURL, options: .atomic)
    }

    private func load<T: Decodable & Sendable>(_ type: T.Type, from url: URL) -> LoadResult<T> {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return .missing }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return .corrupted(message: error.localizedDescription)
        }
        let issues = DecodeIssues()
        do {
            let value = try JSONCoding.makeDecoder(issues: issues).decode(type, from: data)
            return .loaded(value, issues: issues.messages)
        } catch {
            return .corrupted(message: error.localizedDescription)
        }
    }

    /// Renames a damaged file to `<name>.corrupt-<timestamp>` so it is preserved for inspection.
    /// Returns the new location, or nil when the file does not exist or cannot be moved.
    @discardableResult
    public func quarantine(_ url: URL) -> URL? {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = "\(url.lastPathComponent).corrupt-\(formatter.string(from: Date()))"
        let directory = url.deletingLastPathComponent()
        var destination = directory.appendingPathComponent(base)
        var suffix = 1
        while fileManager.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent("\(base)-\(suffix)")
            suffix += 1
        }
        do {
            try fileManager.moveItem(at: url, to: destination)
            return destination
        } catch {
            return nil
        }
    }
}

/// Thread-safe append-only technical log with size-based rotation.
public final class FileLogger: @unchecked Sendable {
    public let fileURL: URL
    public let maxBytes: Int
    private let lock = NSLock()
    private let formatter: ISO8601DateFormatter

    public init(fileURL: URL, maxBytes: Int = 1_048_576) {
        self.fileURL = fileURL
        self.maxBytes = max(1024, maxBytes)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        self.formatter = formatter
    }

    /// Appends one timestamped line. Returns false if the line could not be written.
    @discardableResult
    public func log(_ message: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let line = "\(formatter.string(from: Date())) \(message)\n"
        guard let data = line.data(using: .utf8) else { return false }
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let currentSize = fileSize()
            if currentSize > 0, currentSize + data.count > maxBytes {
                try rotate()
            }
            if !fileManager.fileExists(atPath: fileURL.path) {
                try data.write(to: fileURL, options: .atomic)
                return true
            }
            let handle = try FileHandle(forWritingTo: fileURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }

    /// Returns at most `maxBytes` from the end of the log, starting at a line boundary.
    public func tail(maxBytes: Int = 16_384) -> String {
        lock.lock()
        defer { lock.unlock() }
        let limit = max(0, maxBytes)
        guard limit > 0, let data = try? Data(contentsOf: fileURL) else { return "" }
        guard data.count > limit else { return String(decoding: data, as: UTF8.self) }
        let slice = data.suffix(limit)
        if let newline = slice.firstIndex(of: 0x0A) {
            let start = slice.index(after: newline)
            if start < slice.endIndex {
                return String(decoding: slice[start...], as: UTF8.self)
            }
        }
        // The slice is a single truncated line: drop leading UTF-8 continuation bytes so the
        // decoded text never starts with a broken replacement character.
        var start = slice.startIndex
        while start < slice.endIndex, (slice[start] & 0xC0) == 0x80 {
            start = slice.index(after: start)
        }
        return String(decoding: slice[start...], as: UTF8.self)
    }

    private func fileSize() -> Int {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
            let size = attributes[.size] as? NSNumber
        else { return 0 }
        return size.intValue
    }

    private func rotate() throws {
        let fileManager = FileManager.default
        let archive = fileURL.appendingPathExtension("1")
        if fileManager.fileExists(atPath: archive.path) {
            try fileManager.removeItem(at: archive)
        }
        try fileManager.moveItem(at: fileURL, to: archive)
    }
}
