import SwiftUI

/// Seven-day activity bar chart for the unified single-page card: one bar per calendar day, today
/// highlighted, the peak day labeled with its count, and the week total in the header.
struct WeekActivityChart: View {
    let series: [DailyUsagePoint]   // oldest first, today last
    var title = "last 7 days"
    var currency: String? = nil
    var appearance: GlassAppearance = .liquidGlass
    var cornerRadius: CGFloat = 14

    private static let narrowWeekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEEE"   // narrow weekday, e.g. "M"
        return f
    }()

    /// Dollar mode when any point carries a cost (Claude's local logs); token mode otherwise.
    private var usesCost: Bool { series.contains { ($0.cost ?? 0) > 0 } }
    private func value(_ point: DailyUsagePoint) -> Double {
        usesCost ? (point.cost ?? 0) : Double(point.tokens)
    }
    private func label(_ value: Double) -> String {
        usesCost ? Fmt.money(value, currency: currency) : Fmt.tokens(Int(value))
    }
    private var total: Double { series.reduce(0) { $0 + value($1) } }
    private var maxValue: Double { series.map(value).max() ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 9.0, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.55))
                Spacer()
                if total > 0 {
                    Text(label(total)).font(.system(size: 9.0, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.84))
                }
            }
            if maxValue == 0 {
                Spacer(minLength: 0)
                Text("no activity this week")
                    .font(.system(size: 10)).foregroundStyle(.primary.opacity(0.4))
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                GeometryReader { geo in
                    HStack(alignment: .bottom, spacing: 5) {
                        ForEach(series) { point in
                            bar(point, available: geo.size.height)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                }
                .padding(.top, 1)
                .frame(minHeight: 26)
            }
            HStack(spacing: 5) {
                ForEach(series) { point in
                    Text(dayLetter(point.date))
                        .font(.system(size: 8.0, weight: isToday(point.date) ? .bold : .regular))
                        .foregroundStyle(.primary.opacity(isToday(point.date) ? 0.9 : 0.45))
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassCard(cornerRadius: cornerRadius, appearance: appearance)
    }

    private func bar(_ point: DailyUsagePoint, available: CGFloat) -> some View {
        let v = value(point)
        let fraction = maxValue > 0 ? v / maxValue : 0
        let isPeak = v == maxValue && v > 0
        let today = isToday(point.date)
        // ~11pt stays reserved for the peak label so the tallest bar never collides with it.
        let barHeight = max(3, max(0, available - 11) * fraction)
        let barFill: AnyShapeStyle = {
            if v == 0 {
                return AnyShapeStyle(Color.primary.opacity(0.14))
            }
            if today {
                return AnyShapeStyle(LinearGradient(
                    colors: [Color.primary.opacity(0.95), Color.primary.opacity(0.68)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
            }
            return AnyShapeStyle(LinearGradient(
                colors: [Color.primary.opacity(0.52), Color.primary.opacity(0.30)],
                startPoint: .top,
                endPoint: .bottom
            ))
        }()
        return VStack(spacing: 2) {
            Spacer(minLength: 0)
            if isPeak {
                Text(label(v))
                    .font(.system(size: 8.0, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(1).fixedSize()
            }
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(barFill)
                .frame(height: barHeight)
        }
        .frame(maxWidth: .infinity)
    }

    private func isToday(_ date: Date) -> Bool { Calendar.current.isDateInToday(date) }

    private func dayLetter(_ date: Date) -> String {
        Self.narrowWeekdayFormatter.string(from: date)
    }
}
