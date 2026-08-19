import Foundation
import SwiftUI

@MainActor
final class ReaderEngine: ObservableObject {
    @Published var mode: ReadingMode = .rsvp
    @Published var isPlaying = false
    @Published var currentIndex: Int
    @Published var wpm: Int
    @Published var showControls = true

    let bookID: UUID
    let words: [String]

    private weak var store: LibraryStore?
    private var playbackTask: Task<Void, Never>?
    private var unsavedWords = 0
    private var activeStart: Date?

    init(book: BookRecord, words: [String], store: LibraryStore, wpm: Int) {
        self.bookID = book.id
        self.words = words
        self.store = store
        self.currentIndex = min(max(0, book.currentWordIndex), max(words.count - 1, 0))
        self.wpm = min(max(10, (wpm / 10) * 10), 2000)
    }

    deinit { playbackTask?.cancel() }

    var currentWord: String { words.indices.contains(currentIndex) ? words[currentIndex] : "" }
    var progress: Double { words.isEmpty ? 0 : min(1, Double(currentIndex + 1) / Double(words.count)) }
    var remainingWords: Int { max(0, words.count - currentIndex - 1) }
    var estimatedMinutesRemaining: Int {
        guard wpm > 0 else { return 0 }
        return Int(ceil(Double(remainingWords) / Double(wpm)))
    }

    func togglePlayback() { isPlaying ? pause() : play() }

    func play() {
        guard !words.isEmpty, !isPlaying else { return }
        if currentIndex >= words.count - 1 { currentIndex = 0 }
        isPlaying = true
        unsavedWords += 1
        activeStart = Date()
        playbackTask?.cancel()
        playbackTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.isPlaying {
                let word = self.currentWord
                let delay = self.delayNanoseconds(for: word)
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled, self.isPlaying else { break }
                if self.currentIndex >= self.words.count - 1 {
                    self.pause()
                    break
                }
                self.currentIndex += 1
                self.unsavedWords += 1
                if self.unsavedWords >= 20 { self.flushProgress(keepActive: true) }
            }
        }
    }

    func pause() {
        guard isPlaying || activeStart != nil else { return }
        isPlaying = false
        playbackTask?.cancel()
        playbackTask = nil
        flushProgress(keepActive: false)
    }

    func jump(by delta: Int) {
        let wasPlaying = isPlaying
        if wasPlaying { pause() }
        currentIndex = min(max(0, currentIndex + delta), max(words.count - 1, 0))
        store?.setPosition(bookID: bookID, currentWordIndex: currentIndex)
        if wasPlaying { play() }
    }

    func seek(to fraction: Double) {
        let wasPlaying = isPlaying
        if wasPlaying { pause() }
        let target = Int((Double(max(words.count - 1, 0)) * min(max(fraction, 0), 1)).rounded())
        currentIndex = target
        store?.setPosition(bookID: bookID, currentWordIndex: currentIndex)
        if wasPlaying { play() }
    }

    func changeWPM(_ newValue: Int) {
        wpm = min(max(10, (newValue / 10) * 10), 2000)
    }

    func finishSession() { pause() }

    private func flushProgress(keepActive: Bool) {
        var seconds = 0.0
        if let activeStart {
            seconds = Date().timeIntervalSince(activeStart)
        }
        store?.updateProgress(
            bookID: bookID,
            currentWordIndex: currentIndex,
            wordsTraversedDelta: unsavedWords,
            readingSecondsDelta: seconds
        )
        unsavedWords = 0
        self.activeStart = keepActive && isPlaying ? Date() : nil
    }

    private func delayNanoseconds(for word: String) -> UInt64 {
        let base = 60.0 / Double(max(wpm, 10))
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        var multiplier = 1.0
        if trimmed.hasSuffix(".") || trimmed.hasSuffix("!") || trimmed.hasSuffix("?") { multiplier = 1.8 }
        else if trimmed.hasSuffix(";") || trimmed.hasSuffix(":") { multiplier = 1.45 }
        else if trimmed.hasSuffix(",") { multiplier = 1.25 }
        if trimmed.count >= 14 { multiplier *= 1.15 }
        return UInt64(base * multiplier * 1_000_000_000)
    }
}

struct ORPWord: View {
    let word: String
    let fontSize: CGFloat

    private var parts: (String, String, String) {
        let chars = Array(word)
        guard !chars.isEmpty else { return ("", "", "") }
        let pivot: Int
        switch chars.count {
        case 0...1: pivot = 0
        case 2...5: pivot = 1
        case 6...9: pivot = 2
        case 10...13: pivot = 3
        default: pivot = min(4, chars.count - 1)
        }
        return (
            String(chars.prefix(pivot)),
            String(chars[pivot]),
            String(chars.dropFirst(pivot + 1))
        )
    }

    var body: some View {
        let value = parts
        HStack(spacing: 0) {
            Text(value.0)
            Text(value.1).foregroundStyle(.tint)
            Text(value.2)
        }
        .font(.system(size: fontSize, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.45)
        .accessibilityLabel(word)
    }
}
