import Foundation

/// One multiple-choice question in the Daily Challenge.
struct DailyQuestion: Identifiable, Equatable {
    let id: Int
    let prompt: String
    let clubID: String?       // show a club crest if set
    let portraitID: String?   // show a player portrait if set
    let options: [String]
    let correctIndex: Int

    var correctAnswer: String { options[correctIndex] }
}

/// Deterministic RNG so a given day always produces the same challenge.
struct DailySeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

enum DailyChallenge {
    static let questionCount = 5

    /// A stable seed for the calendar day (YYYYMMDD).
    static func seed(for date: Date = Date()) -> UInt64 {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let value = (c.year ?? 2026) * 10_000 + (c.month ?? 1) * 100 + (c.day ?? 1)
        return UInt64(value)
    }

    /// A friendly label for today (e.g. "Mon 27 Jul").
    static func label(for date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM"
        return f.string(from: date)
    }
}

// MARK: - Today's result

/// The first (scored) run of a day's Daily. Replays are practice and never
/// overwrite it, so the score people share is the honest one.
struct DailyResult: Codable, Equatable {
    /// `DailyChallenge.seed` of the day this was played.
    let daySeed: UInt64
    /// One mark per question, in order (`true` = correct).
    let marks: [Bool]

    var correct: Int { marks.filter(\.self).count }
    var total: Int { marks.count }
    var isPerfect: Bool { total > 0 && correct == total }

    /// A short verdict for the result screen and the share card.
    var headline: String {
        guard total > 0 else { return "Daily complete" }
        switch Double(correct) / Double(total) {
        case 1: return "Perfect day"
        case 0.8...: return "So close"
        case 0.6...: return "Solid shift"
        case 0.2...: return "Tough fixture"
        default: return "Off day"
        }
    }

    /// 🟩/🟥 grid — shows how it went without revealing any answer.
    var emojiGrid: String { marks.map { $0 ? "🟩" : "🟥" }.joined() }
}

/// Persists today's scored result so Home, the share sheet and the widget can
/// show it after the challenge screen is closed.
enum DailyResultStore {
    private static let key = "dailyResultV1"

    static func today(defaults: UserDefaults = .standard, now: Date = Date()) -> DailyResult? {
        guard let data = defaults.data(forKey: key),
              let result = try? JSONDecoder().decode(DailyResult.self, from: data),
              result.daySeed == DailyChallenge.seed(for: now) else { return nil }
        return result
    }

    /// Saves the day's result. No-op (returns the existing one) if today already has a score.
    @discardableResult
    static func saveIfFirst(marks: [Bool], defaults: UserDefaults = .standard, now: Date = Date()) -> DailyResult {
        if let existing = today(defaults: defaults, now: now) { return existing }
        let result = DailyResult(daySeed: DailyChallenge.seed(for: now), marks: marks)
        if let data = try? JSONEncoder().encode(result) {
            defaults.set(data, forKey: key)
        }
        DailyStreakBridge.publishResult(marks: marks, day: now)
        return result
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

// MARK: - Sharing & week strip

extension DailyChallenge {
    /// Spoiler-free text for the share sheet: date, grid, score and streak only.
    static func shareText(result: DailyResult, streak: Int, date: Date = Date()) -> String {
        var lines = [
            "FTMP Daily · \(label(for: date))",
            "\(result.emojiGrid) \(result.correct)/\(result.total)",
        ]
        if streak > 0 { lines.append("🔥 \(streak)-day streak") }
        lines.append(result.isPerfect ? "Perfect day. Can you match it?" : "Can you beat me?")
        return lines.joined(separator: "\n")
    }

    /// One day in the 7-day strip (oldest first, today last).
    struct WeekDay: Identifiable, Equatable {
        let id: Int
        let letter: String
        let completed: Bool
        let isToday: Bool
    }

    /// The trailing week, derived from the streak: a streak of N ending on
    /// `lastCompleted` means those N consecutive days were played.
    static func week(streak: Int, lastCompleted: Date?, now: Date = Date(),
                     calendar: Calendar = .current) -> [WeekDay] {
        let today = calendar.startOfDay(for: now)
        let lastDay = lastCompleted.map { calendar.startOfDay(for: $0) }
        let symbols = calendar.veryShortWeekdaySymbols
        return (0..<7).map { index in
            let daysAgo = 6 - index
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            var completed = false
            if let lastDay, streak > 0 {
                let gap = calendar.dateComponents([.day], from: day, to: lastDay).day ?? -1
                completed = gap >= 0 && gap < streak
            }
            let weekday = calendar.component(.weekday, from: day)
            return WeekDay(id: index, letter: symbols[(weekday - 1) % symbols.count],
                           completed: completed, isToday: daysAgo == 0)
        }
    }

    /// Time until the next Daily unlocks (local midnight), e.g. "7h 41m".
    static func timeUntilNext(now: Date = Date(), calendar: Calendar = .current) -> String {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let minutes = max(0, Int(tomorrow.timeIntervalSince(now) / 60))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(max(1, minutes))m"
    }
}
