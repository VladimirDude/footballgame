import SwiftUI
import UIKit
import CoreTransferable
import UniformTypeIdentifiers

/// Fixed brand colours for Daily surfaces that must look the same everywhere
/// (the shared image, the Home hero). Matches the pitch-green hero used across
/// the app (`BrowseTheme.pitchGradient` / `DSHero`) with the classic orange.
enum DailyBrand {
    static let pitchTop = Color(red: 0.10, green: 0.50, blue: 0.22)
    static let pitchBottom = Color(red: 0.03, green: 0.24, blue: 0.13)
    static let flame = Color(red: 0.98, green: 0.58, blue: 0.16)
    static let right = Color(red: 0.36, green: 0.86, blue: 0.52)
    static let wrong = Color(red: 1.0, green: 0.42, blue: 0.42)

    static var gradient: LinearGradient {
        LinearGradient(colors: [pitchTop, pitchBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Faint pitch markings (halfway line + centre circle) behind Daily hero surfaces.
struct DailyPitchLines: View {
    var opacity: Double = 0.08

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height) * 0.9
            ZStack {
                Circle()
                    .stroke(.white.opacity(opacity), lineWidth: 2)
                    .frame(width: d, height: d)
                Circle()
                    .fill(.white.opacity(opacity))
                    .frame(width: 8, height: 8)
                Rectangle()
                    .fill(.white.opacity(opacity))
                    .frame(height: 2)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .offset(x: geo.size.width * 0.32, y: -geo.size.height * 0.18)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One right/wrong tile per question — the spoiler-free "grid".
struct DailyMarkTiles: View {
    let marks: [Bool]
    /// Total slots; unanswered ones render as empty placeholders.
    var total: Int = DailyChallenge.questionCount
    var size: CGFloat = 40
    /// Index to highlight as "in play" (runner only).
    var current: Int? = nil
    /// `false` when the tiles sit on a light surface (light-mode runner).
    var onDark: Bool = true

    private var ink: Color { onDark ? .white : .black }

    var body: some View {
        HStack(spacing: size * 0.2) {
            ForEach(0..<max(total, marks.count), id: \.self) { i in
                tile(i)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(marks.filter(\.self).count) of \(marks.count) correct")
    }

    @ViewBuilder
    private func tile(_ i: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        if i < marks.count {
            shape
                .fill(marks[i] ? (onDark ? DailyBrand.right : DSColor.success) : (onDark ? DailyBrand.wrong : DSColor.danger))
                .frame(width: size, height: size)
                .overlay(
                    Image(systemName: marks[i] ? "checkmark" : "xmark")
                        .font(.system(size: size * 0.42, weight: .heavy))
                        .foregroundStyle(onDark ? .black.opacity(0.65) : .white)
                )
        } else {
            shape
                .fill(ink.opacity(i == current ? (onDark ? 0.22 : 0.10) : (onDark ? 0.10 : 0.05)))
                .frame(width: size, height: size)
                .overlay(shape.stroke(ink.opacity(i == current ? 0.7 : 0.18), lineWidth: 1.5))
                .overlay(
                    Text("\(i + 1)")
                        .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                        .foregroundStyle(ink.opacity(i == current ? 0.95 : 0.45))
                )
        }
    }
}

/// The image people send to friends: score, grid and streak — never the answers.
/// Uses fixed colours and sizes so it renders identically off-screen.
struct DailyShareCard: View {
    let result: DailyResult
    let streak: Int
    let dateLabel: String

    static let size = CGSize(width: 360, height: 450)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "soccerball")
                    .font(.system(size: 20, weight: .bold))
                Text("FTMP")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                Spacer()
                Text("DAILY · \(dateLabel.uppercased())")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .kerning(0.8)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(.white.opacity(0.16)))
            }
            .foregroundStyle(.white)

            Spacer(minLength: 0)

            Text(result.headline.uppercased())
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .kerning(2)
                .foregroundStyle(DailyBrand.flame)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(result.correct)")
                    .font(.system(size: 112, weight: .heavy, design: .rounded))
                Text("/\(result.total)")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .foregroundStyle(.white)
            .padding(.top, -6)

            DailyMarkTiles(marks: result.marks, total: result.total, size: 46)
                .padding(.top, 2)

            Spacer(minLength: 0)

            if streak > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(DailyBrand.flame)
                    Text("\(streak)-day streak")
                        .foregroundStyle(.white)
                }
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Capsule().fill(.black.opacity(0.28)))
            }

            Text(result.isPerfect ? "Can you match it?" : "Can you beat me?")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.78))
                .padding(.top, 14)
        }
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(
            ZStack {
                DailyBrand.gradient
                DailyPitchLines()
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.medium)
    }

    /// Renders the card to a PNG-ready image (3× → 1080 × 1350).
    @MainActor
    func renderImage() -> UIImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        return renderer.uiImage
    }
}

/// The rendered card as a shareable PNG file.
struct DailyShareImage: Transferable {
    let image: UIImage

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            item.image.pngData() ?? Data()
        }
        .suggestedFileName("FTMP Daily.png")
    }
}

/// "Share result" — opens the system share sheet with the card image plus the
/// emoji-grid text. Falls back to text-only if the image can't be rendered.
struct DailyShareButton<Label: View>: View {
    let result: DailyResult
    let streak: Int
    @ViewBuilder var label: () -> Label

    @State private var rendered: UIImage?

    private var text: String { DailyChallenge.shareText(result: result, streak: streak) }
    private var title: String { "FTMP Daily · \(result.correct)/\(result.total)" }

    var body: some View {
        Group {
            if let rendered {
                ShareLink(
                    item: DailyShareImage(image: rendered),
                    subject: Text(title),
                    message: Text(text),
                    preview: SharePreview(title, image: Image(uiImage: rendered))
                ) { label() }
            } else {
                ShareLink(item: text, subject: Text(title)) { label() }
            }
        }
        .task(id: "\(result.marks)-\(streak)") {
            rendered = DailyShareCard(result: result, streak: streak, dateLabel: DailyChallenge.label()).renderImage()
        }
    }
}

#Preview("Share card") {
    DailyShareCard(result: DailyResult(daySeed: 0, marks: [true, true, false, true, true]),
                   streak: 12, dateLabel: "Fri 25 Dec")
        .padding()
}
