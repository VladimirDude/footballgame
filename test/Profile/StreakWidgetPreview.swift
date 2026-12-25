import SwiftUI

/// Short how-to for adding the Daily Streak widget to the Home Screen.
struct StreakWidgetTutorial: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpacing.lg) {
                    Text("Your streak is pinned here. To also put it on your Home Screen:")
                        .dsFont(.body)
                        .foregroundStyle(DSColor.textSecondary)

                    VStack(alignment: .leading, spacing: DSSpacing.md) {
                        step(number: "1", title: "Go to the Home Screen",
                             detail: "Leave FTMP and long-press an empty area until the icons jiggle.")
                        step(number: "2", title: "Add a widget",
                             detail: "Tap Edit in the top corner, then Add Widget.")
                        step(number: "3", title: "Find Daily Streak",
                             detail: "Search for “FTMP”, open it, choose Daily Streak (small or medium), then tap Add Widget.")
                    }
                    .dsCard()
                }
                .padding(DSSpacing.md)
            }
            .background(DSColor.groupedBackground.ignoresSafeArea())
            .navigationTitle("Home Screen widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Got it") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func step(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: DSSpacing.sm) {
            Text(number)
                .dsFont(.subheadline)
                .fontWeight(.bold)
                .foregroundStyle(DSColor.onAccent)
                .frame(width: 28, height: 28)
                .background(Circle().fill(DSColor.accent))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dsFont(.headline)
                    .foregroundStyle(DSColor.textPrimary)
                Text(detail)
                    .dsFont(.subheadline)
                    .foregroundStyle(DSColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// In-app twin of the Home Screen widget (medium size), shown on the You tab
/// when the user taps “Add streak widget”. Keep visually in sync with
/// `StreakWidget/DailyStreakWidget.swift`.
struct DailyStreakWidgetCard: View {
    let streak: Int
    let completedToday: Bool
    let dayLabel: String
    var lastCompleted: Date? = nil
    var result: DailyResult? = nil

    private var week: [DailyChallenge.WeekDay] {
        DailyChallenge.week(streak: streak, lastCompleted: lastCompleted)
    }

    private var statusText: String {
        if completedToday { return result.map { "Done · \($0.correct)/\($0.total)" } ?? "Done today" }
        return streak > 0 ? "Keep it alive" : "Play today"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: "soccerball").font(.system(size: 11, weight: .bold))
                    Text("FTMP DAILY")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .kerning(0.6)
                }
                .foregroundStyle(.white.opacity(0.8))

                Spacer(minLength: 2)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(streak)")
                        .font(.system(size: 52, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Image(systemName: "flame.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(streak > 0 ? DailyBrand.flame : .white.opacity(0.35))
                }
                Text("day streak")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.top, -2)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Image(systemName: completedToday ? "checkmark.circle.fill" : "play.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(statusText)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .lineLimit(1)
                }
                .foregroundStyle(completedToday ? .white : DailyBrand.pitchBottom)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(completedToday ? AnyShapeStyle(.white.opacity(0.16)) : AnyShapeStyle(DailyBrand.flame)))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("THIS WEEK")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .kerning(0.6)
                    .foregroundStyle(.white.opacity(0.6))
                HStack(spacing: 0) {
                    ForEach(week) { day in
                        VStack(spacing: 3) {
                            ZStack {
                                Circle().fill(day.completed ? DailyBrand.flame : .white.opacity(0.14))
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
                            Text(day.letter)
                                .font(.system(size: 9, weight: day.isToday ? .heavy : .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(day.isToday ? 1 : 0.55))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                if let result {
                    HStack(spacing: 4) {
                        DailyMarkTiles(marks: result.marks, total: result.total, size: 18)
                        Text("\(result.correct)/\(result.total)")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.leading, 4)
                    }
                } else {
                    Text(completedToday ? "Back tomorrow for a new set" : "\(DailyChallenge.questionCount) questions waiting")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.22)))
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .frame(height: 158)
        .background(
            ZStack {
                DailyBrand.gradient
                DailyPitchLines(opacity: 0.07)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
        .dynamicTypeSize(.medium)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily streak \(streak) days. \(completedToday ? "Completed today" : "Not completed today").")
    }
}
