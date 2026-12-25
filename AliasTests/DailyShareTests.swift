import XCTest
@testable import test

/// Daily result, share text and week strip (the pieces behind the share card,
/// the Home hero and the widget).
final class DailyShareTests: XCTestCase {

    private func makeDefaults() -> UserDefaults {
        let name = "DailyShareTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    func testShareTextShowsScoreGridAndStreakOnly() {
        let result = DailyResult(daySeed: 20261225, marks: [true, true, false, true, true])
        let text = DailyChallenge.shareText(result: result, streak: 7, date: day(2026, 12, 25))
        XCTAssertTrue(text.contains("🟩🟩🟥🟩🟩 4/5"))
        XCTAssertTrue(text.contains("7-day streak"))
        XCTAssertTrue(text.hasPrefix("FTMP Daily · "))
        XCTAssertEqual(text.components(separatedBy: "\n").count, 4)
    }

    func testShareTextOmitsStreakLineWhenZero() {
        let result = DailyResult(daySeed: 1, marks: [false, false, false, false, false])
        let text = DailyChallenge.shareText(result: result, streak: 0)
        XCTAssertFalse(text.contains("streak"))
        XCTAssertTrue(text.contains("0/5"))
    }

    func testFirstResultOfTheDayIsKeptAndExpiresNextDay() {
        let defaults = makeDefaults()
        let today = day(2026, 12, 25)
        XCTAssertNil(DailyResultStore.today(defaults: defaults, now: today))

        DailyResultStore.saveIfFirst(marks: [true, false, true, true, true], defaults: defaults, now: today)
        // A practice replay must not overwrite the scored run.
        let kept = DailyResultStore.saveIfFirst(marks: [true, true, true, true, true], defaults: defaults, now: today)
        XCTAssertEqual(kept.correct, 4)
        XCTAssertEqual(DailyResultStore.today(defaults: defaults, now: today)?.marks, [true, false, true, true, true])

        XCTAssertNil(DailyResultStore.today(defaults: defaults, now: day(2026, 12, 26)))
        DailyResultStore.clear(defaults: defaults)
        XCTAssertNil(DailyResultStore.today(defaults: defaults, now: today))
    }

    func testWeekStripMarksTheStreakDays() {
        let today = day(2026, 12, 25)
        // 3-day streak, last played yesterday → today still open.
        let week = DailyChallenge.week(streak: 3, lastCompleted: day(2026, 12, 24), now: today)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.map(\.completed), [false, false, false, true, true, true, false])
        XCTAssertEqual(week.map(\.isToday), [false, false, false, false, false, false, true])

        let none = DailyChallenge.week(streak: 0, lastCompleted: nil, now: today)
        XCTAssertFalse(none.contains(where: \.completed))
    }

    @MainActor
    func testDailyQuestionsAreIdenticalForTheSameDay() {
        let seed = DailyChallenge.seed(for: day(2026, 12, 25))
        let a = ClubDataStore.shared.makeDailyQuestions(seed: seed)
        let b = ClubDataStore.shared.makeDailyQuestions(seed: seed)
        XCTAssertEqual(a, b)
    }
}
