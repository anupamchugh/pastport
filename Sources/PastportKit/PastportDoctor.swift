import Foundation

/// One local check. A doctor report names tools and files. It does not name pages.
public struct DoctorCheck: Equatable, Sendable {
    public let name: String
    public let passed: Bool
    public let detail: String
}

public enum PastportDoctor {
    public struct Probe: Sendable {
        public var sqlite3Executable: Bool
        public var historyDatabaseCount: Int
        public var historyReadable: Bool
        public var headless: Bool

        public init(sqlite3Executable: Bool, historyDatabaseCount: Int, historyReadable: Bool, headless: Bool) {
            self.sqlite3Executable = sqlite3Executable
            self.historyDatabaseCount = historyDatabaseCount
            self.historyReadable = historyReadable
            self.headless = headless
        }
    }

    public static func checks(_ probe: Probe) -> [DoctorCheck] {
        let history: DoctorCheck
        if probe.historyDatabaseCount == 0 {
            history = DoctorCheck(name: "safari-history", passed: false, detail: "No Safari History.db was found.")
        } else if probe.historyReadable {
            history = DoctorCheck(
                name: "safari-history",
                passed: true,
                detail: "\(probe.historyDatabaseCount) History.db file(s) are readable. Doctor did not open them."
            )
        } else {
            history = DoctorCheck(
                name: "safari-history",
                passed: false,
                detail: "History.db is present but this process cannot read it. Grant Full Disk Access, then try again."
            )
        }
        return [
            DoctorCheck(
                name: "sqlite3",
                passed: probe.sqlite3Executable,
                detail: probe.sqlite3Executable ? "/usr/bin/sqlite3 is present." : "/usr/bin/sqlite3 is missing."
            ),
            history,
            DoctorCheck(
                name: "lock",
                passed: true,
                detail: probe.headless
                    ? "This process was started with --no-lock or PASTPORT_NO_LOCK=1."
                    : "Touch ID stays on. Pass --no-lock or set PASTPORT_NO_LOCK=1 to skip it in this process."
            ),
        ]
    }

    public static func text(_ checks: [DoctorCheck]) -> String {
        checks.map { "\($0.passed ? "ok" : "no")  \($0.name)  \($0.detail)" }.joined(separator: "\n")
    }
}
