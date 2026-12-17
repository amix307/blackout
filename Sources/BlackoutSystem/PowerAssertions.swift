import AppKit
import BlackoutCore
import Foundation
import IOKit.pwr_mgt

/// One system-wide power assertion as reported by IOPMCopyAssertionsByProcess.
public struct PowerAssertion: Equatable, Sendable {
    public var pid: Int
    public var processName: String
    public var bundleIdentifier: String?
    public var assertName: String
    public var assertType: String
    public var trueType: String

    public init(
        pid: Int,
        processName: String,
        bundleIdentifier: String?,
        assertName: String,
        assertType: String,
        trueType: String
    ) {
        self.pid = pid
        self.processName = processName
        self.bundleIdentifier = bundleIdentifier
        self.assertName = assertName
        self.assertType = assertType
        self.trueType = trueType
    }
}

public enum PowerAssertionsReader {
    /// Reads system-wide power assertions using IOPMCopyAssertionsByProcess.
    /// No special permission is required; the same data is shown by `pmset -g assertions`.
    public static func read() -> [PowerAssertion] {
        var unmanaged: Unmanaged<CFDictionary>?
        let result = IOPMCopyAssertionsByProcess(&unmanaged)
        guard result == 0, let dictionary = unmanaged?.takeRetainedValue() as? [Int: [[String: Any]]] else {
            return []
        }
        var assertions: [PowerAssertion] = []
        for (pid, entries) in dictionary {
            let bundle = NSRunningApplication(processIdentifier: pid_t(pid))?.bundleIdentifier
            for entry in entries {
                assertions.append(
                    PowerAssertion(
                        pid: pid,
                        processName: entry["Process Name"] as? String ?? "",
                        bundleIdentifier: bundle,
                        assertName: entry["AssertName"] as? String ?? "",
                        assertType: entry["AssertType"] as? String ?? "",
                        trueType: entry["AssertionTrueType"] as? String ?? ""
                    ))
            }
        }
        return assertions.sorted { ($0.pid, $0.assertName) < ($1.pid, $1.assertName) }
    }
}
