import SwiftUI

/// The Daily Challenge as the headline destination on the You tab: streak,
/// the trailing week, today's result and one big call to action.
struct DailyHeroCard: View {
    let streak: Int
    let completedToday: Bool
    let lastCompleted: Date?
    /// Missed yesterday but the streak can still be saved.
    let atRisk: Bool
    /// Today's scored result, once played.
    let result: DailyResult?
    let onPlay: () -> Void

    private var week: [DailyChallenge.WeekDay] {
        DailyChallenge.week(streak: streak, lastCompleted: lastCompleted)
    }

    private var title: String {
        if completedToday {
            if let result { return "\(result.headline) · \(result.correct)/\(result.total)" }
            return "Done for today"
        }
        return "Today's \(DailyChallenge.questionCount) questions"
    }

    private var subtitle: String {
        if completedToday { return "Next Daily in \(DailyChallenge.timeUntilNext())" }
        if atRisk { return "You missed a day — play now or repair your streak" }
        if streak > 0 { return "Play to make it \(streak + 1) days in a row" }
        return "Same quiz for everyone. Start your streak today."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpacing.md) {
            HStack(alignment: .center) {
                Label {
                    Text("DAILY CHALLENGE").kerning(0.8)
                } icon: {
                    Image(systemName: "calendar.badge.clock")
                }
                .font(.caption.weight(.heavy))
                .foregroundStyle(.white.opacity(0.85))

                Spacer(minLength: DSSpacing.xs)

                HStack(spacing: 5) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(streak > 0 ? DailyBrand.flame : .white.opacity(0.5))
                    Text("\(streak)")
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                }
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .padding(.horizontal, DSSpacing.sm)
                .padding(.vertical, 6)
                .background(Capsule().fill(.black.opacity(0.28)))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(streak)-day streak")
            }

            VStack(alignment: .leading, spacing: DSSpacing.xxs) {
                Text(title)
                    .dsFont(.title2)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .dsFont(.subheadline)
                    .foregroundStyle(.white.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }

            weekStrip

            if completedToday {
                HStack(spacing: DSSpacing.sm) {
                    if let result {
                        DailyShareButton(result: result, streak: streak) {
                            ctaLabel("Share result", icon: "square.and.arrow.up", filled: true)
                        }
                        .buttonStyle(DSPressStyle())
                    }
                    Button(action: onPlay) {
                        ctaLabel(result == nil ? "Replay" : "View", icon: result == nil ? "arrow.counterclockwise" : "chart.bar.fill",
                                 filled: result == nil)
                    }
                    .buttonStyle(DSPressStyle())
                }
            } else {
                Button(action: onPlay) {
                    ctaLabel(atRisk ? "Save my streak" : "Play today's Daily", icon: "play.fill", filled: true)
                }
                .buttonStyle(DSPressStyle())
            }
        }
        .padding(DSSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                DailyBrand.gradient
                DailyPitchLines()
            }
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.xl, style: .continuous))
            .dsElevation(DSElevation.md)
        )
        .accessibilityElement(children: .contain)
    }

    private var weekStrip: some View {
        HStack(spacing: 0) {
            ForEach(week) { day in
                VStack(spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(day.completed ? DailyBrand.flame : .white.opacity(0.12))
                        if day.isToday && !day.completed {
                            Circle().strokeBorder(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        }
                        if day.completed {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .heavy))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 30, height: 30)
                    Text(day.letter)
                        .font(.caption2.weight(day.isToday ? .heavy : .semibold))
                        .foregroundStyle(.white.opacity(day.isToday ? 1 : 0.6))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, DSSpacing.sm)
        .padding(.horizontal, DSSpacing.xxs)
        .background(RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous).fill(.black.opacity(0.20)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(week.filter(\.completed).count) of the last 7 days played")
    }

    private func ctaLabel(_ title: String, icon: String, filled: Bool) -> some View {
        HStack(spacing: DSSpacing.xs) {
            Image(systemName: icon)
            Text(title).dsFont(.headline).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 50)
        .foregroundStyle(filled ? DailyBrand.pitchBottom : .white)
        .background(
            RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous)
                .fill(filled ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.16)))
        )
        .contentShape(Rectangle())
    }
}
