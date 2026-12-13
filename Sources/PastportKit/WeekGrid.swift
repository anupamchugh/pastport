import Foundation

/// One cell of pages opened: a weekday and an hour. An empty cell is zero pages, not time asleep.
public struct WeekHour: Identifiable, Sendable, Equatable {
    public let weekday: Int
    public let weekdayName: String
    public let hour: Int
    public let visits: Int
    public var id: String { "\(weekday)-\(hour)" }

    public init(weekday: Int, weekdayName: String, hour: Int, visits: Int) {
        self.weekday = weekday
        self.weekdayName = weekdayName
        self.hour = hour
        self.visits = visits
    }
}

public enum WeekGrid {
    /// 168 cells, Sunday through Saturday in `calendar` order, hours 0...23.
    public static func slots(from visits: [Visit], calendar: Calendar = .current) -> [WeekHour] {
        let names = weekdayNames(calendar: calendar)
        var counts: [String: Int] = [:]
        for visit in visits {
            let weekday = calendar.component(.weekday, from: visit.time)
            let hour = calendar.component(.hour, from: visit.time)
            counts["\(weekday)-\(hour)", default: 0] += 1
        }
        return (1...7).flatMap { weekday in
            (0...23).map { hour in
                WeekHour(
                    weekday: weekday,
                    weekdayName: names[weekday - 1],
                    hour: hour,
                    visits: counts["\(weekday)-\(hour)"] ?? 0
                )
            }
        }
    }

    public static func weekdayNames(calendar: Calendar) -> [String] {
        let symbols = calendar.shortWeekdaySymbols
        guard symbols.count == 7 else { return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"] }
        return symbols
    }
}
