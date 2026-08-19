import SwiftUI

struct RSVPReaderPane: View {
    @ObservedObject var engine: ReaderEngine
    let fontSize: Double
    let font: ReaderFont
    let characterSpacing: Double
    let fastPrefix: Bool

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 20) {
                Spacer()
                ZStack {
                    Rectangle().fill(.secondary.opacity(0.12)).frame(width: 1, height: 22).offset(y: -52)
                    Rectangle().fill(.secondary.opacity(0.12)).frame(width: 1, height: 22).offset(y: 52)
                    ORPWord(
                        word: engine.currentWord,
                        font: font.swiftUIFont(size: fontSize, weight: .regular),
                        characterSpacing: characterSpacing,
                        fastPrefix: fastPrefix,
                        italic: engine.tokens.indices.contains(engine.currentIndex)
                            ? engine.tokens[engine.currentIndex].italicized : false
                    )
                    .frame(maxWidth: geometry.size.width - 36)
                }
                .frame(height: 180)
                if engine.showControls {
                    Text("Tap anywhere to \(engine.isPlaying ? "pause" : "read")")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { engine.togglePlayback() }
        }
    }
}

struct PhraseReaderPane: View {
    @ObservedObject var engine: ReaderEngine
    let fontSize: Double
    let font: ReaderFont
    let characterSpacing: Double
    let fastPrefix: Bool

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            ReaderPhraseText(
                tokens: Array(engine.tokens[engine.currentIndex..<min(engine.tokens.count, engine.currentIndex + engine.playbackStep)]),
                fontSize: fontSize * 0.72,
                font: font,
                characterSpacing: characterSpacing,
                fastPrefix: fastPrefix
            )
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 28)
            if engine.showControls {
                Text("\(engine.playbackStep)-word phrases")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { engine.togglePlayback() }
    }
}
