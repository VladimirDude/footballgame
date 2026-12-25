import SwiftUI

/// The Daily Challenge: a fixed set of multiple-choice questions, the same for
/// everyone each day. The first run of the day is scored (streak + XP + the
/// result people share); later runs are practice. Uses the same pitch backdrop,
/// themed panels and option buttons as the Games modes.
struct DailyChallengeView: View {
    @EnvironmentObject private var progress: GameProgressStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Snapshotted at creation so a parent re-render can never swap the set mid-run.
    @State private var questions: [DailyQuestion]

    init(questions: [DailyQuestion]) {
        _questions = State(initialValue: questions)
    }

    @State private var index = 0
    @State private var selected: Int?
    @State private var revealed = false
    /// Marks for the run in progress.
    @State private var marks: [Bool] = []
    @State private var showResults = false
    /// Today's scored result (set on first completion; survives replays).
    @State private var official: DailyResult?
    /// `true` when today already has a score, so this run doesn't count.
    @State private var isPractice = false
    @State private var earnedXPThisRun = false
    @State private var practiceScore: Int?
    @State private var copied = false
    @State private var didSetUp = false

    private var theme: GameModeTheme { GameModeTheme.theme(for: .guessLeague, colorScheme: colorScheme) }

    var body: some View {
        ZStack {
            GameModeBackdrop(tab: .guessLeague)

            VStack(spacing: GameDesign.spacingMD) {
                header
                Group {
                    if questions.isEmpty {
                        emptyDailyView
                    } else if showResults, let official {
                        resultsView(official)
                            .transition(.opacity)
                    } else {
                        questionView(questions[index])
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .safeAreaPadding(.top, 8)
            .padding(.horizontal)
            .adaptiveContentWidth(AdaptiveLayout.gameMaxWidth)
        }
        .environment(\.gameTheme, theme)
        .animation(GameMotion.adaptive(GameMotion.silky, reduceMotion: reduceMotion), value: showResults)
        .onAppear(perform: setUp)
    }

    private func setUp() {
        guard !didSetUp else { return }
        didSetUp = true
        official = DailyResultStore.today()
        if official != nil {
            isPractice = true
            showResults = true   // already played today → land on the result, ready to share
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: GameDesign.spacingSM) {
            Image(systemName: "calendar.badge.clock")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(theme.gold)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Daily Challenge")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(theme.textPrimary)
                Text(isPractice && !showResults ? "Practice round · \(DailyChallenge.label())" : DailyChallenge.label())
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.textMuted)
            }

            Spacer(minLength: 0)

            HStack(spacing: 5) {
                Image(systemName: "flame.fill").foregroundStyle(theme.amber)
                Text("\(progress.progress.dailyStreak)")
                    .foregroundStyle(theme.textPrimary)
                    .contentTransition(.numericText())
            }
            .font(.subheadline.weight(.bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(theme.surfaceFill).overlay(Capsule().stroke(theme.panelStroke, lineWidth: 1)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(progress.progress.dailyStreak)-day streak")

            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.textPrimary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(theme.surfaceFill).overlay(Circle().stroke(theme.panelStroke, lineWidth: 1)))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(GamePressButtonStyle())
            .accessibilityLabel("Close")
        }
    }

    // MARK: - Empty

    private var emptyDailyView: some View {
        VStack(spacing: GameDesign.spacingMD) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(DSColor.warning)
            Text("No questions today")
                .font(.title3.bold())
                .foregroundStyle(theme.textPrimary)
            Text("Check back later — the daily set isn't available yet.")
                .font(.subheadline)
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
            GamePrimaryButton(title: "Done", icon: nil) { dismiss() }
        }
        .padding(GameDesign.spacingXL)
        .frame(maxWidth: .infinity)
        .gameThemedPanel()
        .padding(.top, GameDesign.spacingXL)
    }

    // MARK: - Question

    private func questionView(_ q: DailyQuestion) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: GameDesign.spacingMD) {
                progressPanel

                VStack(spacing: GameDesign.spacingSM) {
                    if let clubID = q.clubID {
                        ClubLogoImage(clubID: clubID, style: .hero)
                    } else if let pid = q.portraitID {
                        PlayerPortraitImage(playerID: pid, style: .card)
                    }
                    Text(q.prompt)
                        .font(.title3.bold())
                        .foregroundStyle(theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(GameDesign.spacingLG)
                .frame(maxWidth: .infinity)
                .gameThemedPanel()

                VStack(spacing: 10) {
                    ForEach(Array(q.options.enumerated()), id: \.offset) { i, option in
                        optionButton(q, i, option)
                    }
                }

                if revealed {
                    GamePrimaryButton(
                        title: index == questions.count - 1 ? "See result" : "Next question",
                        icon: "arrow.right.circle.fill",
                        action: advance
                    )
                    .transition(.gamePresent)
                }
            }
            .padding(.bottom, GameDesign.spacingXL)
            .id(index)
            .transition(.opacity)
        }
        .animation(GameMotion.adaptive(GameMotion.silky, reduceMotion: reduceMotion), value: revealed)
        .animation(GameMotion.adaptive(GameMotion.silky, reduceMotion: reduceMotion), value: index)
    }

    /// "Question 2 of 5" + one tile per question, filling in green/red as you go.
    private var progressPanel: some View {
        HStack(spacing: GameDesign.spacingSM) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Question \(min(index + 1, questions.count)) of \(questions.count)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(theme.textPrimary)
                Text("\(marks.filter(\.self).count) correct")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(theme.textMuted)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            DailyMarkTiles(marks: marks, total: questions.count, size: 30,
                           current: revealed ? nil : index, onDark: colorScheme == .dark)
        }
        .padding(.horizontal, GameDesign.spacingMD)
        .padding(.vertical, 10)
        .gameThemedPanel()
    }

    private func optionButton(_ q: DailyQuestion, _ i: Int, _ option: String) -> some View {
        let isCorrect = i == q.correctIndex
        let isChosen = i == selected
        let fill: Color = revealed ? (isCorrect ? GameDesign.success.opacity(0.22)
                                     : (isChosen ? GameDesign.danger.opacity(0.22) : theme.panelFill))
                                   : theme.panelFill
        let border: Color = revealed ? (isCorrect ? GameDesign.success
                                       : (isChosen ? GameDesign.danger : theme.panelStroke))
                                     : theme.panelStroke
        return Button {
            answer(q, i)
        } label: {
            HStack {
                Text(option).font(.headline).foregroundStyle(theme.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer()
                if revealed && isCorrect {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(GameDesign.success)
                } else if revealed && isChosen {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(GameDesign.danger)
                }
            }
            .padding(.horizontal, GameDesign.spacingMD)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity)
            .background(fill, in: RoundedRectangle(cornerRadius: GameDesign.radiusMD, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: GameDesign.radiusMD, style: .continuous)
                    .stroke(border, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!revealed)   // not `.disabled`: that would dim the revealed answer
        .accessibilityLabel(option)
        .accessibilityValue(revealed ? (isCorrect ? "Correct answer" : (isChosen ? "Your answer, wrong" : "")) : "")
    }

    // MARK: - Flow

    private func answer(_ q: DailyQuestion, _ i: Int) {
        guard !revealed else { return }
        selected = i
        revealed = true
        let correct = i == q.correctIndex
        marks.append(correct)
        if correct { HapticFeedback.success() } else { HapticFeedback.error() }
        // Last question answered: the day counts even if they close before "See result".
        if index == questions.count - 1 { completeRun() }
    }

    private func completeRun() {
        guard !questions.isEmpty, marks.count == questions.count else { return }
        if isPractice {
            practiceScore = marks.filter(\.self).count
        } else {
            let wasDone = progress.dailyCompletedToday
            official = DailyResultStore.saveIfFirst(marks: marks)
            progress.recordDailyCompleted()   // no-op if already recorded today
            if !wasDone { earnedXPThisRun = true }
        }
    }

    private func advance() {
        // Ignore a second tap that lands while the old "Next" button is still fading out.
        guard revealed else { return }
        if index == questions.count - 1 {
            completeRun()
            showResults = true
        } else {
            index += 1
            selected = nil
            revealed = false
        }
    }

    private func startPractice() {
        isPractice = true
        practiceScore = nil
        marks = []
        index = 0
        selected = nil
        revealed = false
        showResults = false
    }

    private func close() {
        completeRun()
        dismiss()
    }

    // MARK: - Results

    private func resultsView(_ result: DailyResult) -> some View {
        let streak = progress.progress.dailyStreak
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: GameDesign.spacingMD) {
                // The card shown here is exactly what gets shared.
                Color.clear
                    .aspectRatio(DailyShareCard.size.width / DailyShareCard.size.height, contentMode: .fit)
                    .frame(maxWidth: 310)
                    .overlay {
                        GeometryReader { geo in
                            DailyShareCard(result: result, streak: streak, dateLabel: DailyChallenge.label())
                                .scaleEffect(geo.size.width / DailyShareCard.size.width)
                                .frame(width: geo.size.width, height: geo.size.height)
                        }
                    }
                    .shadow(color: .black.opacity(0.28), radius: 18, y: 10)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(result.headline). \(result.correct) of \(result.total) correct. \(streak)-day streak.")

                HStack(spacing: 0) {
                    resultStat(icon: "star.fill", tint: theme.gold,
                               value: earnedXPThisRun ? "+50 XP" : "Done",
                               label: earnedXPThisRun ? "Daily bonus" : "Today's Daily")
                    Rectangle().fill(theme.panelStroke).frame(width: 1, height: 32).padding(.horizontal, 12)
                    resultStat(icon: "clock.fill", tint: theme.amber,
                               value: DailyChallenge.timeUntilNext(), label: "Next Daily")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, GameDesign.spacingMD)
                .padding(.vertical, 10)
                .gameThemedPanel()

                if let practiceScore {
                    Text("Practice round: \(practiceScore)/\(questions.count) · today's score stays \(result.correct)/\(result.total)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                }

                DailyShareButton(result: result, streak: streak) {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.up")
                        Text("Share with friends").font(.subheadline.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(DSColor.onAccent)
                    .background(RoundedRectangle(cornerRadius: GameDesign.radiusMD, style: .continuous).fill(theme.accent))
                    .contentShape(Rectangle())
                }
                .buttonStyle(GamePressButtonStyle())

                HStack(spacing: 10) {
                    secondaryButton(copied ? "Copied" : "Copy text", icon: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = DailyChallenge.shareText(result: result, streak: streak)
                        HapticFeedback.light()
                        copied = true
                    }
                    secondaryButton("Practice", icon: "arrow.counterclockwise", action: startPractice)
                    secondaryButton("Done", icon: nil) { dismiss() }
                }

                Text("Sharing shows your score and streak — never the answers.")
                    .font(.caption)
                    .foregroundStyle(theme.textMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, GameDesign.spacingXL)
        }
    }

    private func resultStat(icon: String, tint: Color, value: String, label: String) -> some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(tint.opacity(0.18)).frame(width: 30, height: 30)
                Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.subheadline.weight(.bold)).foregroundStyle(theme.textPrimary)
                Text(label).font(.caption2.weight(.medium)).foregroundStyle(theme.textMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func secondaryButton(_ title: String, icon: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.caption.weight(.bold)) }
                Text(title).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(theme.textPrimary)
            .background(
                RoundedRectangle(cornerRadius: GameDesign.radiusMD, style: .continuous)
                    .fill(theme.panelFill)
                    .overlay(RoundedRectangle(cornerRadius: GameDesign.radiusMD, style: .continuous)
                        .stroke(theme.panelStroke, lineWidth: 1))
            )
        }
        .buttonStyle(GamePressButtonStyle())
        .accessibilityLabel(title)
    }
}
