import Charts
import PastportKit
import SwiftUI

/// Pages opened across the week. Empty cells stay empty.
public struct WeekGridChart: View {
    let visits: [Visit]

    public init(visits: [Visit]) { self.visits = visits }

    public var body: some View {
        let calendar = Calendar.current
        let slots = WeekGrid.slots(from: visits, calendar: calendar)
        VStack(alignment: .leading, spacing: 8) {
            Text("Pages by day and hour").font(.headline).foregroundStyle(Palette.ink)
            Text("Each cell is pages opened in this window. An empty cell means no page was opened then.")
                .font(.caption).foregroundStyle(Palette.muted)
            Chart(slots) { slot in
                RectangleMark(
                    x: .value("Hour", slot.hour),
                    y: .value("Day", slot.weekdayName)
                )
                .foregroundStyle(fill(for: slot))
            }
            .chartXScale(domain: 0...23)
            .chartYScale(domain: WeekGrid.weekdayNames(calendar: calendar))
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let hour = value.as(Int.self) {
                            Text("\(hour)")
                        }
                    }
                }
            }
            .frame(height: 220)
            .accessibilityLabel("Pages opened by weekday and hour")
        }
    }

    private func fill(for slot: WeekHour) -> AnyShapeStyle {
        if slot.visits == 0 { return AnyShapeStyle(Palette.muted.opacity(0.12)) }
        let strength = min(1, 0.3 + Double(slot.visits) / 20)
        return AnyShapeStyle(Palette.accent.opacity(strength))
    }
}
