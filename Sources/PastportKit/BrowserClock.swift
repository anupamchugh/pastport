import Foundation

/// Clock conversions for browser history databases.
///
/// Safari stores `visit_time` as seconds since 2001-01-01 (`Date.timeIntervalSinceReferenceDate`).
/// Chromium stores microseconds since 1601-01-01. The offset is the seconds between those epochs.
public enum BrowserClock {
    public static let chromiumEpochOffset: TimeInterval = 11_644_473_600

    public static func date(chromiumMicroseconds: Int64) -> Date {
        let seconds = Double(chromiumMicroseconds) / 1_000_000
        return Date(timeIntervalSince1970: seconds - chromiumEpochOffset)
    }
}
