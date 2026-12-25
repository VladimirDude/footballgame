import WidgetKit
import SwiftUI

/// Minimal duplicate of the app-group bridge — widget target can't see `test/`.
private enum WidgetStreakStore {
    static let appGroupID = "group.com.ftmpapp.app"
    static let kind = "DailyStreakWidget"

    /// Streak state as it should read at `date` (so a midnight entry can be precomputed).
    static func entry(at date: Date) -> DailyStreakEntry {
        let suite = UserDefaults(suiteName: appGroupID)
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        let stored = suite?.integer(forKey: "dailyStreak") ?? 0

        var streak = stored
        var completedToday = suite?.bool(forKey: "dailyCompletedToday") ?? false   // legacy fallback
        var lastDay: Date?

        let raw = suite?.double(forKey: "dailyLastCompletedDay") ?? 0
        if raw > 0 {
            let last = cal.startOfDay(for: Date(timeIntervalSince1970: raw))
            let gap = cal.dateComponents([.day], from: last, to: today).day ?? 999
            streak = gap <= 2 ? stored : 0
            completedToday = gap == 0
            lastDay = last
        }

        // Today's per-question marks ("1"/"0"), only if they belong to this day.
        var marks: [Bool] = []
        let resultDay = suite?.double(forKey: "dailyResultDay") ?? 0
        if completedToday, resultDay > 0,
           cal.isDate(Date(timeIntervalSince1970: resultDay), inSameDayAs: today) {
            marks = (suite?.string(forKey: "dailyResultMarks") ?? "").map { $0 == "1" }
        }

        // Trailing week, oldest first: a streak of N ending on `lastDay` = those N days played.
        let symbols = cal.veryShortWeekdaySymbols
        let week: [DailyStreakEntry.Day] = (0..<7).map { index in
            let daysAgo = 6 - index
            let day = cal.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            var done = false
            if let lastDay, streak > 0 {
                let gap = cal.dateComponents([.day], from: day, to: lastDay).day ?? -1
                done = gap >= 0 && gap < streak
            } else if lastDay == nil, daysAgo == 0 {
                done = completedToday
            }
            let weekday = cal.component(.weekday, from: day)
            return .init(letter: symbols[(weekday - 1) % symbols.count], completed: done, isToday: daysAgo == 0)
        }

        return DailyStreakEntry(date: date, streak: streak, completedToday: completedToday,
                                marks: marks, week: week)
    }
}

struct DailyStreakEntry: TimelineEntry {
    struct Day: Hashable {
        let letter: String
        let completed: Bool
        let isToday: Bool
    }

    let date: Date
    let streak: Int
    let completedToday: Bool
    /// Today's right/wrong marks (empty until played).
    let marks: [Bool]
    let week: [Day]

    var score: String? {
        marks.isEmpty ? nil : "\(marks.filter { $0 }.count)/\(marks.count)"
    }

    static let sample = DailyStreakEntry(
        date: .now, streak: 7, completedToday: true,
        marks: [true, true, false, true, true],
        week: zip(["S", "S", "M", "T", "W", "T", "F"], [false, true, true, true, true, true, true])
            .enumerated().map { Day(letter: $1.0, completed: $1.1, isToday: $0 == 6) }
    )
}

struct DailyStreakProvider: TimelineProvider {
    func placeholder(in context: Context) -> DailyStreakEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (DailyStreakEntry) -> Void) {
        completion(context.isPreview ? .sample : WidgetStreakStore.entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DailyStreakEntry>) -> Void) {
        // Now, plus a precomputed entry at local midnight so "done today" flips
        // with the calendar day even if the reload is delivered late.
        let cal = Calendar.current
        let now = Date()
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))
            ?? now.addingTimeInterval(60 * 60)
        let entries = [WidgetStreakStore.entry(at: now), WidgetStreakStore.entry(at: tomorrow)]
        completion(Timeline(entries: entries, policy: .after(tomorrow.addingTimeInterval(60))))
    }
}

struct DailyStreakWidget: Widget {
    let kind = WidgetStreakStore.kind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DailyStreakProvider()) { entry in
            DailyStreakWidgetView(entry: entry)
                .widgetURL(URL(string: "ftmp://daily")!)
        }
        .configurationDisplayName("Daily Streak")
        .description("Your FTMP Daily streak, this week and today's score.")
        .supportedFamilies([.systemSmall, .systemMedium,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Look (mirrors the app's pitch-green hero + orange accent)

private enum WidgetStyle {
    static let flame = Color(red: 0.98, green: 0.58, blue: 0.16)
    static let right = Color(red: 0.36, green: 0.86, blue: 0.52)
    static let wrong = Color(red: 1.0, green: 0.42, blue: 0.42)
    static let ink = Color(red: 0.03, green: 0.20, blue: 0.11)

    static func background(_ scheme: ColorScheme) -> LinearGradient {
        let colors: [Color] = scheme == .dark
            ? [Color(red: 0.06, green: 0.30, blue: 0.15), Color(red: 0.02, green: 0.12, blue: 0.08)]
            : [Color(red: 0.12, green: 0.56, blue: 0.24), Color(red: 0.04, green: 0.34, blue: 0.16)]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct DailyStreakWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: DailyStreakEntry

    private var statusText: String {
        if entry.completedToday { return entry.score.map { "Done · \($0)" } ?? "Done today" }
        return entry.streak > 0 ? "Keep it alive" : "Play today"
    }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        case .systemMedium: medium.containerBackground(for: .widget) { background }
        default: small.containerBackground(for: .widget) { background }
        }
    }

    private var background: some View {
        ZStack {
            WidgetStyle.background(colorScheme)
            // Faint centre circle, like the in-app Daily hero.
            GeometryReader { geo in
                let d = geo.size.height * 1.05
                Circle()
                    .stroke(.white.opacity(0.07), lineWidth: 2)
                    .frame(width: d, height: d)
                    .position(x: geo.size.width * 0.92, y: geo.size.height * 0.22)
            }
        }
    }

    // MARK: Home Screen

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "soccerball")
                .font(.system(size: 11, weight: .bold))
            Text("FTMP DAILY")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .kerning(0.6)
        }
        .foregroundStyle(.white.opacity(0.8))
    }

    private func streakBlock(numberSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: -2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(entry.streak)")
                    .font(.system(size: numberSize, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                Image(systemName: "flame.fill")
                    .font(.system(size: numberSize * 0.42, weight: .bold))
                    .foregroundStyle(entry.streak > 0 ? WidgetStyle.flame : .white.opacity(0.35))
            }
            .widgetAccentable()
            Text("day streak")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    /// Orange "Play today" call to action, or a quiet "Done · 4/5" confirmation.
    private var statusPill: some View {
        HStack(spacing: 4) {
            Image(systemName: entry.completedToday ? "checkmark.circle.fill" : "play.fill")
                .font(.system(size: 10, weight: .bold))
            Text(statusText)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(entry.completedToday ? .white : WidgetStyle.ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule().fill(entry.completedToday ? AnyShapeStyle(.white.opacity(0.16)) : AnyShapeStyle(WidgetStyle.flame))
        )
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 2)
            streakBlock(numberSize: 50)
            Spacer(minLength: 4)
            statusPill
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var medium: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                header
                Spacer(minLength: 2)
                streakBlock(numberSize: 52)
                Spacer(minLength: 4)
                statusPill
            }
            .frame(maxHeight: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                Text("THIS WEEK")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .kerning(0.6)
                    .foregroundStyle(.white.opacity(0.6))
                weekStrip
                if entry.marks.isEmpty {
                    Text(entry.completedToday ? "Back tomorrow for a new set" : "5 questions waiting")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    markTiles
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.22)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var weekStrip: some View {
        HStack(spacing: 0) {
            ForEach(Array(entry.week.enumerated()), id: \.offset) { _, day in
                VStack(spacing: 3) {
                    ZStack {
                        Circle().fill(day.completed ? WidgetStyle.flame : .white.opacity(0.14))
                        if day.isToday && !day.completed {
                            Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5)
                        }
                        if day.completed {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 18, height: 18)
                    .widgetAccentable(day.completed)
                    Text(day.letter)
                        .font(.system(size: 9, weight: day.isToday ? .heavy : .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(day.isToday ? 1 : 0.55))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var markTiles: some View {
        HStack(spacing: 4) {
            ForEach(Array(entry.marks.enumerated()), id: \.offset) { _, mark in
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(mark ? WidgetStyle.right : WidgetStyle.wrong)
                    .frame(width: 18, height: 18)
                    .overlay(
                        Image(systemName: mark ? "checkmark" : "xmark")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(.black.opacity(0.65))
                    )
            }
            if let score = entry.score {
                Text(score)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.leading, 4)
            }
        }
    }

    // MARK: Lock Screen

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -1) {
                Image(systemName: entry.completedToday ? "flame.fill" : "flame")
                    .font(.system(size: 13, weight: .bold))
                Text("\(entry.streak)")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .widgetAccentable()
        }
        .containerBackground(for: .widget) { Color.clear }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("FTMP Daily", systemImage: "soccerball")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .widgetAccentable()
            Text("\(Image(systemName: "flame.fill")) \(entry.streak)-day streak")
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(entry.completedToday ? (entry.score.map { "Done today · \($0)" } ?? "Done today") : "Today's quiz is waiting")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color.clear }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var inline: some View {
        Label(
            entry.completedToday ? "\(entry.streak)-day streak · done" : "\(entry.streak)-day streak · play today",
            systemImage: "flame.fill"
        )
    }

    private var accessibilitySummary: String {
        "FTMP Daily. \(entry.streak)-day streak. "
            + (entry.completedToday ? (entry.score.map { "Done today, \($0)." } ?? "Done today.") : "Not played today.")
    }
}

#Preview("Small", as: .systemSmall) {
    DailyStreakWidget()
} timeline: {
    DailyStreakEntry.sample
    DailyStreakEntry(date: .now, streak: 3, completedToday: false, marks: [], week: DailyStreakEntry.sample.week)
}

#Preview("Medium", as: .systemMedium) {
    DailyStreakWidget()
} timeline: {
    DailyStreakEntry.sample
}
