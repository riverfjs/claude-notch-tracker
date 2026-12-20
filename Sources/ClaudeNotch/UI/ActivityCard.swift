import SwiftUI

enum ActivityChartMode: String, Sendable {
    case week, heatmap

    init(persisted raw: String?) {
        self = raw == ActivityChartMode.heatmap.rawValue ? .heatmap : .week
    }

    var toggled: ActivityChartMode { self == .week ? .heatmap : .week }
}

enum HeatmapGeometry {
    static let cell: CGFloat = 5
    static let gap: CGFloat = 1.15
    static let monthLabelHeight: CGFloat = 9
    static let levelOpacity: [Double] = [0.07, 0.28, 0.48, 0.7, 0.92]
    static var pitch: CGFloat { cell + gap }
    static var gridHeight: CGFloat { 7 * pitch - gap }

    static func weeks(fitting width: CGFloat) -> Int {
        min(DailyUsagePoint.historyDays / 7, max(1, Int((width + gap) / pitch)))
    }

    static func level(of value: Double, among values: [Double]) -> Int {
        guard value > 0 else { return 0 }
        let sorted = values.filter { $0 > 0 }.sorted()
        guard !sorted.isEmpty else { return 0 }
        let thresholds = [0.25, 0.5, 0.75].map { sorted[Int((Double(sorted.count - 1) * $0).rounded(.down))] }
        return 1 + thresholds.filter { value > $0 }.count
    }

    static func columns(weeks: Int, endingAt today: Date, calendar: Calendar) -> [[Date?]] {
        let start = calendar.startOfDay(for: today)
        let row = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        guard let weekStart = calendar.date(byAdding: .day, value: -row, to: start),
              let first = calendar.date(byAdding: .day, value: -7 * (weeks - 1), to: weekStart) else { return [] }
        return (0..<weeks).map { column in
            (0..<7).map { row in
                guard let day = calendar.date(byAdding: .day, value: column * 7 + row, to: first),
                      day <= start else { return nil }
                return day
            }
        }
    }
}

struct ActivityCard: View {
    let series: [DailyUsagePoint]
    let source: String
    var currency: String? = nil
    let mode: ActivityChartMode
    let width: CGFloat
    var appearance: GlassAppearance = .liquidGlass
    var cornerRadius: CGFloat = 14
    let toggle: @MainActor () -> Void

    private var usesCost: Bool { series.contains { ($0.cost ?? 0) > 0 } }
    private var weeks: Int { HeatmapGeometry.weeks(fitting: width - 18) }
    private var heatmapDays: [DailyUsagePoint] { Array(series.suffix(weeks * 7)) }
    private var week: [DailyUsagePoint] { Array(series.suffix(7)) }

    private func value(_ point: DailyUsagePoint) -> Double {
        usesCost ? (point.cost ?? 0) : Double(point.tokens)
    }

    private func label(_ value: Double) -> String {
        usesCost ? Fmt.money(value, currency: currency) : Fmt.tokens(Int(value))
    }

    private var title: String {
        mode == .week ? "7 days · \(source)" : "\(weeks) weeks · \(source)"
    }

    private var otherTitle: String { mode == .week ? "\(weeks) weeks" : "7 days" }

    private var total: Double {
        (mode == .week ? week : heatmapDays).reduce(0) { $0 + value($1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 9.0, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.55))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if total > 0 {
                    Text(label(total)).font(.system(size: 9.0, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.84))
                        .lineLimit(1)
                }
                HStack(spacing: 2.5) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 7, weight: .semibold))
                    Text(otherTitle)
                        .font(.system(size: 8, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(.primary.opacity(0.68))
                .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                .glassPill(appearance: appearance)
            }
            switch mode {
            case .week:
                WeekBars(series: week, value: value, label: label)
            case .heatmap:
                ActivityHeatmap(series: heatmapDays, weeks: weeks, value: value, label: label)
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassCard(cornerRadius: cornerRadius, appearance: appearance)
        .contentShape(Rectangle())
        .onTapGesture { toggle() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityHint("Switches to the last \(otherTitle)")
        .accessibilityAddTraits(.isButton)
        .help("Click to show the last \(otherTitle)")
    }
}

struct WeekBars: View {
    let series: [DailyUsagePoint]
    let value: (DailyUsagePoint) -> Double
    let label: (Double) -> String

    private static let narrowWeekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEEE"
        return f
    }()

    private var maxValue: Double { series.map(value).max() ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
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
                    Text(Self.narrowWeekdayFormatter.string(from: point.date))
                        .font(.system(size: 8.0, weight: isToday(point.date) ? .bold : .regular))
                        .foregroundStyle(.primary.opacity(isToday(point.date) ? 0.9 : 0.45))
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func bar(_ point: DailyUsagePoint, available: CGFloat) -> some View {
        let v = value(point)
        let fraction = maxValue > 0 ? v / maxValue : 0
        let isPeak = v == maxValue && v > 0
        let today = isToday(point.date)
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
}

struct ActivityHeatmap: View {
    let series: [DailyUsagePoint]
    let weeks: Int
    let value: (DailyUsagePoint) -> Double
    let label: (Double) -> String

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("MMM")
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let values = Dictionary(series.map { (calendar.startOfDay(for: $0.date), value($0)) },
                                uniquingKeysWith: +)
        let all = Array(values.values)
        let columns = HeatmapGeometry.columns(weeks: weeks, endingAt: today, calendar: calendar)
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top, spacing: HeatmapGeometry.gap) {
                ForEach(columns.indices, id: \.self) { column in
                    VStack(spacing: HeatmapGeometry.gap) {
                        ForEach(0..<7, id: \.self) { row in
                            cell(columns[column][row], values: values, all: all, today: today)
                        }
                    }
                }
            }
            .frame(height: HeatmapGeometry.gridHeight, alignment: .topLeading)
            monthLabels(columns: columns, calendar: calendar)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func cell(_ day: Date?, values: [Date: Double], all: [Double], today: Date) -> some View {
        if let day {
            let v = values[day] ?? 0
            let level = HeatmapGeometry.level(of: v, among: all)
            RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                .fill(Color.primary.opacity(HeatmapGeometry.levelOpacity[level]))
                .overlay {
                    if day == today {
                        RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.9), lineWidth: 0.8)
                    }
                }
                .frame(width: HeatmapGeometry.cell, height: HeatmapGeometry.cell)
                .help("\(Self.dayFormatter.string(from: day)) · \(v > 0 ? label(v) : "none")")
        } else {
            Color.clear.frame(width: HeatmapGeometry.cell, height: HeatmapGeometry.cell)
        }
    }

    private func monthLabels(columns: [[Date?]], calendar: Calendar) -> some View {
        var labels: [(column: Int, text: String)] = []
        var lastMonth: Int?
        for (index, column) in columns.enumerated() {
            guard let first = column.compactMap({ $0 }).first else { continue }
            let month = calendar.component(.month, from: first)
            if month != lastMonth {
                if lastMonth != nil || calendar.component(.day, from: first) <= 7,
                   labels.last.map({ index - $0.column >= 3 }) ?? true {
                    labels.append((index, Self.monthFormatter.string(from: first)))
                }
                lastMonth = month
            }
        }
        return ZStack(alignment: .topLeading) {
            ForEach(labels, id: \.column) { item in
                Text(item.text)
                    .font(.system(size: 7.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.45))
                    .fixedSize()
                    .offset(x: CGFloat(item.column) * HeatmapGeometry.pitch)
            }
        }
        .frame(maxWidth: .infinity, minHeight: HeatmapGeometry.monthLabelHeight,
               maxHeight: HeatmapGeometry.monthLabelHeight, alignment: .topLeading)
    }
}
