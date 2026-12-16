import Foundation
import SwiftUI

@MainActor
final class ReaderEngine: ObservableObject {
    @Published var mode: ReadingMode = .book {
        willSet {
            guard newValue != mode else { return }
            if isPlaying { pause() }
            if mode == .listen {
                closeAudio()
                narrationFinished = false
                speechError = nil
            }
            bookReadingTracker.update(.left, at: uptime)
            recordCurrentSegment()
        }
        didSet {
            guard mode != oldValue else { return }
            resetCurrentSegment()
        }
    }
    @Published var isPlaying = false
    @Published var speechError: String?
    @Published private(set) var sleepDeadline: Date?
    @Published private(set) var speechRate = UserDefaults.standard.object(forKey: "speechRate") as? Double ?? 1
    @Published private(set) var voiceID = UserDefaults.standard.string(forKey: "speechVoice") ?? ""
    private var narrator: SpeechPlayer?
    private var sleepTask: Task<Void, Never>?
    private var narrationFinished = false
    @Published var currentIndex: Int
    @Published var wpm: Int
    @Published var showControls = true
    @Published private(set) var viewportPages: [Range<Int>] = []
    @Published private(set) var bookNavigationRevision = 0

    @Published var pacing: ReaderPacing
    @Published var speedRamping: Bool
    @Published var phraseSize: Int

    let bookID: UUID
    let tokens: [ReadingToken]
    let chapters: [DocumentChapter]
    let images: [DocumentImage]
    let paragraphRanges: [Range<Int>]
    private let chapterRanges: [Range<Int>]
    private let imageAnchors: Set<Int>

    private weak var store: LibraryStore?
    private var playbackTask: Task<Void, Never>?
    private var unsavedWords = 0
    private var activeStart: Date? = Date()
    private var firstPlaybackAt: Date?
    private var sessionStartedAt = Date()
    private var sessionWords = 0
    private var sessionSeconds = 0.0
    private var sessionChapterStartWordIndex: Int? = nil
    private var sessionChapterTitle: String? = nil
    private var sessionFinished = false
    private var readerIsActive = true
    private var bookReadingTracker = BookReadingTracker()
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }
    private var backHistory: [Int] = []
    private var forwardHistory: [Int] = []

    init(
        book: BookRecord,
        document: BookDocument,
        store: LibraryStore,
        wpm: Int,
        pacing: ReaderPacing = .recommended,
        speedRamping: Bool = false,
        phraseSize: Int = 3
    ) {
        self.bookID = book.id
        self.tokens = document.tokens
        self.chapters = document.chapters
        self.images = document.inlineImages.enumerated().sorted {
            if $0.element.anchorWordIndex == $1.element.anchorWordIndex { return $0.offset < $1.offset }
            return $0.element.anchorWordIndex < $1.element.anchorWordIndex
        }.map(\.element)
        self.paragraphRanges = Self.makeParagraphRanges(tokens: document.tokens)
        self.chapterRanges = Self.makeChapterRanges(chapters: document.chapters, tokenCount: document.tokens.count)
        self.imageAnchors = Set(document.inlineImages.map(\.anchorWordIndex))
        self.store = store
        let startingIndex = min(max(0, book.currentWordIndex), max(document.tokens.count - 1, 0))
        self.currentIndex = startingIndex
        self.wpm = min(max(10, (wpm / 10) * 10), 2000)
        self.pacing = pacing
        self.speedRamping = speedRamping
        self.phraseSize = min(max(2, phraseSize), 5)
        let chapter = chapterIdentity(at: startingIndex)
        self.sessionChapterStartWordIndex = chapter.startWordIndex
        self.sessionChapterTitle = chapter.title
    }

    deinit { playbackTask?.cancel() }

    var currentWord: String { tokens.indices.contains(currentIndex) ? tokens[currentIndex].text : "" }
    var currentDisplayText: String {
        let end = min(tokens.count, currentIndex + playbackStep)
        guard currentIndex < end else { return "" }
        return ReadingToken.joinedText(tokens[currentIndex..<end])
    }
    var progress: Double { tokens.isEmpty ? 0 : min(1, Double(currentIndex + 1) / Double(tokens.count)) }
    var currentChapterRange: Range<Int> {
        guard !tokens.isEmpty else { return 0..<0 }
        guard let chapterIndex = currentChapterIndex else {
            let end = chapters.first.map { min(max($0.startWordIndex, 1), tokens.count) } ?? tokens.count
            return 0..<end
        }
        return chapterRanges[chapterIndex]
    }
    private var chapterRemainingWords: Int {
        let range = currentChapterRange
        return max(0, range.upperBound - max(range.lowerBound, currentIndex + 1))
    }
    var chapterPagesRemaining: Int {
        guard chapterRemainingWords > 0 else { return 0 }
        let chapter = currentChapterRange
        let viewportCount = viewportPages.filter { page in
            page.upperBound > currentIndex + 1
                && page.lowerBound < chapter.upperBound
                && page.upperBound > chapter.lowerBound
        }.count
        guard !viewportPages.isEmpty else { return 0 }
        return viewportCount
    }
    func chapterTimeRemainingLabel(atWPM readingWPM: Int) -> String {
        guard chapterRemainingWords > 0, readingWPM > 0 else { return "0 min left" }
        let seconds = Int(ceil(Double(chapterRemainingWords) / Double(readingWPM) * 60))
        if seconds < 60 { return "<1 min left" }
        return "\(Int(ceil(Double(seconds) / 60))) min left"
    }
    var remainingWords: Int { max(0, tokens.count - currentIndex - 1) }
    var estimatedMinutesRemaining: Int {
        guard wpm > 0 else { return 0 }
        return Int(ceil(Double(remainingWords) / Double(wpm)))
    }
    func estimatedMinutesRemaining(atWPM readingWPM: Int) -> Int {
        guard readingWPM > 0 else { return estimatedMinutesRemaining }
        return Int(ceil(Double(remainingWords) / Double(readingWPM)))
    }
    var unrecordedReadingSeconds: Double {
        activeStart.map { max(0, Date().timeIntervalSince($0)) } ?? 0
    }
    var pendingListening: PlaybackMetrics {
        guard mode == .listen else { return PlaybackMetrics() }
        return PlaybackMetrics(words: sessionWords + unsavedWords, seconds: sessionSeconds + unrecordedReadingSeconds)
    }
    var currentChapter: DocumentChapter? {
        currentChapterIndex.map { chapters[$0] }
    }
    var canNavigateBack: Bool { !backHistory.isEmpty }
    var canNavigateForward: Bool { !forwardHistory.isEmpty }
    var playbackStep: Int { mode == .phrase ? phraseSize : 1 }

    func togglePlayback() { isPlaying ? pause() : play() }

    func setViewportPages(_ pages: [Range<Int>]) {
        guard viewportPages != pages else { return }
        viewportPages = pages
    }

    func play() {
        guard !sessionFinished, !tokens.isEmpty, !isPlaying else { return }
        if mode == .listen {
            speechError = nil
            if narrationFinished { setPosition(0) }
            if let sleepDeadline, sleepDeadline <= Date() { setSleepTimer(minutes: nil) }
            do {
                try speechPlayer().start()
                isPlaying = true
                sessionStartedAt = Date()
            } catch {
                speechError = error.localizedDescription
            }
            return
        }
        guard mode.isSpeedReading else { return }
        if currentIndex >= tokens.count - 1 { currentIndex = 0 }
        isPlaying = true
        firstPlaybackAt = firstPlaybackAt ?? Date()
        activeStart = Date()
        playbackTask?.cancel()
        playbackTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.isPlaying {
                let end = min(self.tokens.count, self.currentIndex + self.playbackStep)
                let displayedTokens = Array(self.tokens[self.currentIndex..<end])
                var delay = self.delayNanoseconds(for: displayedTokens)
                if self.pacing.enabled,
                   self.imageAnchors.contains(self.currentIndex) {
                    delay += UInt64(self.pacing.imagePauseSeconds * 1_000_000_000)
                }
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled, self.isPlaying else { break }
                if self.currentIndex >= self.tokens.count - 1 {
                    self.pause()
                    break
                }
                let nextIndex = min(self.tokens.count - 1, self.currentIndex + self.playbackStep)
                let traversed = nextIndex - self.currentIndex
                self.currentIndex = nextIndex
                self.unsavedWords += traversed
                self.splitSessionAtChapterBoundaryIfNeeded()
                if self.unsavedWords >= 20 { self.flushProgress(keepActive: true) }
            }
        }
    }

    func pause() {
        if mode == .listen {
            guard isPlaying else { return }
            isPlaying = false
            narrator?.stop()
            if activeStart != nil { flushProgress(keepActive: false) }
            recordCurrentSegment()
            resetCurrentSegment()
            return
        }
        guard mode.isSpeedReading, isPlaying || activeStart != nil else { return }
        isPlaying = false
        playbackTask?.cancel()
        playbackTask = nil
        flushProgress(keepActive: false)
    }

    func jump(by delta: Int) {
        move(to: min(max(0, currentIndex + delta), max(tokens.count - 1, 0)))
    }

    func listen(from index: Int) {
        guard tokens.indices.contains(index) else { return }
        if mode != .listen { mode = .listen }
        navigate(to: index)
        play()
    }

    func skipSentence(forward: Bool) {
        guard mode == .listen, tokens.indices.contains(currentIndex) else { return }
        let sentence = spokenSentence(at: currentIndex)
        let target = forward ? sentence.upperBound + 1 :
            (currentIndex > sentence.lowerBound ? sentence.lowerBound :
                spokenSentence(at: max(0, sentence.lowerBound - 1)).lowerBound)
        if tokens.indices.contains(target), target != currentIndex { move(to: target) }
    }

    private func spokenSentence(at index: Int) -> ClosedRange<Int> {
        let chapter = chapterIndex(containing: index).map { chapterRanges[$0] }
            ?? 0..<(chapters.first?.startWordIndex ?? tokens.count)
        var start = index
        while start > chapter.lowerBound, !tokens[start].startsParagraph,
              !Self.endsSentence(tokens[start - 1].text) { start -= 1 }
        var end = index
        while end + 1 < chapter.upperBound, !tokens[end + 1].startsParagraph,
              !Self.endsSentence(tokens[end].text) { end += 1 }
        return start...end
    }

    func navigate(to index: Int, recordHistory: Bool = true) {
        let target = min(max(0, index), max(tokens.count - 1, 0))
        if recordHistory, target != currentIndex {
            backHistory.append(currentIndex)
            forwardHistory.removeAll()
        }
        move(to: target)
    }

    func trackBookPosition(at index: Int) {
        guard mode == .book, !tokens.isEmpty else { return }
        let target = min(max(0, index), tokens.count - 1)
        guard target != currentIndex else { return }
        setPosition(target)
    }

    func trackBookScroll(centerWord: Int) {
        guard tokens.indices.contains(centerWord) else { return }
        trackBookPosition(at: paragraphRanges[firstParagraphIndex(overlapping: centerWord)].lowerBound)
    }

    func navigateBack() {
        guard let target = backHistory.popLast() else { return }
        forwardHistory.append(currentIndex)
        navigate(to: target, recordHistory: false)
    }

    func navigateForward() {
        guard let target = forwardHistory.popLast() else { return }
        backHistory.append(currentIndex)
        navigate(to: target, recordHistory: false)
    }

    func seek(to fraction: Double) {
        let target = Int((Double(max(tokens.count - 1, 0)) * min(max(fraction, 0), 1)).rounded())
        move(to: target)
    }

    private func move(to target: Int) {
        let wasPlaying = isPlaying
        if wasPlaying { pause() }
        if mode == .book, target != currentIndex {
            bookReadingTracker.update(.left, at: uptime)
            bookNavigationRevision += 1
        }
        setPosition(target)
        if wasPlaying { play() }
    }

    private func setPosition(_ target: Int) {
        narrationFinished = false
        currentIndex = target
        splitSessionAtChapterBoundaryIfNeeded()
        store?.setPosition(bookID: bookID, currentWordIndex: currentIndex)
    }

    func changeWPM(_ newValue: Int) {
        wpm = min(max(10, (newValue / 10) * 10), 2000)
    }

    func resetCurrentSessionStats(bookPace: Int) {
        let visible = bookReadingTracker.visible
        bookReadingTracker = BookReadingTracker()
        bookReadingTracker.setActive(readerIsActive, at: uptime)
        resetCurrentSegment()
        showBookWords(visible, pace: bookPace)
    }

    func showBookWords(_ indices: Set<Int>, pace: Int) {
        guard mode == .book, !sessionFinished else { return }
        let words = indices.filter { index in
            tokens.indices.contains(index) && tokens[index].text.contains { $0.isLetter || $0.isNumber }
        }
        bookReadingTracker.update(.visible(words, pace: pace), at: uptime)
    }

    func setReaderActive(_ active: Bool) {
        guard readerIsActive != active, !sessionFinished else { return }
        readerIsActive = active
        bookReadingTracker.setActive(active, at: uptime)
        if mode == .listen {
            if !active { narrator?.stopPreview() }
            return
        }
        if !active {
            pause()
            recordCurrentSegment()
            resetCurrentSegment()
        } else if mode == .book {
            activeStart = Date()
        }
    }

    func finishSession() {
        pause()
        closeAudio()
        guard !sessionFinished else { return }
        sessionFinished = true
        recordCurrentSegment()
    }

    func sentenceRange(containing index: Int) -> ClosedRange<Int> {
        guard !tokens.isEmpty else { return 0...0 }
        let safeIndex = min(max(0, index), tokens.count - 1)
        var start = safeIndex
        while start > 0, !Self.endsSentence(tokens[start - 1].text) { start -= 1 }
        var end = safeIndex
        while end < tokens.count - 1, !Self.endsSentence(tokens[end].text) { end += 1 }
        return start...end
    }

    func excerpt(for range: ClosedRange<Int>, limit: Int = 30) -> String {
        let lower = min(max(0, range.lowerBound), max(tokens.count - 1, 0))
        let upper = min(max(lower, range.upperBound), max(tokens.count - 1, 0))
        return ReadingToken.joinedText(tokens[lower...min(upper, lower + limit - 1)])
    }

    func contentBlocks(in requestedRange: Range<Int>) -> [ReaderContentBlock] {
        let lowerBound = min(max(0, requestedRange.lowerBound), tokens.count)
        let upperBound = min(max(lowerBound, requestedRange.upperBound), tokens.count)
        let target = lowerBound..<upperBound
        var blocks: [ReaderContentBlock] = []

        var paragraphIndex = firstParagraphIndex(overlapping: target.lowerBound)
        var imageIndex = firstImageIndex(atOrAfter: target.lowerBound)
        while paragraphIndex < paragraphRanges.count {
            let paragraph = paragraphRanges[paragraphIndex]
            guard paragraph.lowerBound < target.upperBound else { break }
            let lower = max(paragraph.lowerBound, target.lowerBound)
            let upper = min(paragraph.upperBound, target.upperBound)
            if lower < upper {
                var cursor = lower
                while imageIndex < images.count, images[imageIndex].anchorWordIndex < upper {
                    let image = images[imageIndex]
                    if image.anchorWordIndex >= lower {
                        let anchor = max(cursor, image.anchorWordIndex)
                        if cursor < anchor {
                            blocks.append(.text(id: "text-\(cursor)-\(anchor)", range: cursor..<anchor))
                        }
                        blocks.append(.image(image))
                        cursor = anchor
                    }
                    imageIndex += 1
                }
                if cursor < upper {
                    blocks.append(.text(id: "text-\(cursor)-\(upper)", range: cursor..<upper))
                }
            }
            paragraphIndex += 1
        }

        if upperBound == tokens.count {
            for image in images where image.anchorWordIndex >= tokens.count {
                blocks.append(.image(image))
            }
        }
        return blocks
    }

    private func firstParagraphIndex(overlapping wordIndex: Int) -> Int {
        var lower = 0
        var upper = paragraphRanges.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if paragraphRanges[middle].upperBound <= wordIndex { lower = middle + 1 } else { upper = middle }
        }
        return lower
    }

    private func firstImageIndex(atOrAfter wordIndex: Int) -> Int {
        var lower = 0
        var upper = images.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if images[middle].anchorWordIndex < wordIndex { lower = middle + 1 } else { upper = middle }
        }
        return lower
    }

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
        sessionWords += unsavedWords
        sessionSeconds += seconds
        unsavedWords = 0
        self.activeStart = keepActive && isPlaying ? Date() : nil
    }

    private func recordCurrentSegment() {
        let endedAt = Date()
        store?.addSession(ReadingSession(
            id: UUID(), bookID: bookID, startedAt: sessionStartedAt, endedAt: endedAt,
            wordsRead: sessionWords, readingSeconds: mode == .book ? unrecordedReadingSeconds : sessionSeconds, mode: mode,
            chapterStartWordIndex: sessionChapterStartWordIndex,
            chapterTitle: sessionChapterTitle,
            bookReadingEstimate: mode == .book ? bookReadingTracker.drain(at: uptime) : nil
        ))
    }

    private func resetCurrentSegment(at date: Date = Date()) {
        sessionStartedAt = date
        sessionWords = 0
        sessionSeconds = 0
        unsavedWords = 0
        let chapter = chapterIdentity(at: currentIndex)
        sessionChapterStartWordIndex = chapter.startWordIndex
        sessionChapterTitle = chapter.title
        activeStart = (readerIsActive && mode == .book) || isPlaying ? date : nil
    }

    private func splitSessionAtChapterBoundaryIfNeeded() {
        let chapter = chapterIdentity(at: currentIndex)
        guard chapter.startWordIndex != sessionChapterStartWordIndex else { return }
        if mode != .book, activeStart != nil {
            flushProgress(keepActive: false)
        }
        recordCurrentSegment()
        resetCurrentSegment()
    }

    private func speechPlayer() -> SpeechPlayer {
        if let narrator { return narrator }
        let player = SpeechPlayer(engine: self)
        narrator = player
        return player
    }

    var narrationTitle: String { store?.book(id: bookID)?.title ?? "TempoRead" }

    func passage(at start: Int) -> SpeechPassage? {
        guard tokens.indices.contains(start) else { return nil }
        let end = chapterIndex(containing: start).map { chapterRanges[$0].upperBound }
            ?? chapters.first?.startWordIndex ?? tokens.count
        return SpeechPassage(tokens: tokens, from: start, until: min(tokens.count, max(start + 1, end)))
    }

    // Credit completed words only. Pausing repeats the highlighted word on resume.
    func speechAdvanced(to index: Int) {
        guard mode == .listen, isPlaying, index >= currentIndex, index <= tokens.count else { return }
        if activeStart == nil { activeStart = Date() }
        unsavedWords += tokens[currentIndex..<index].filter { token in
            token.text.contains { $0.isLetter || $0.isNumber }
        }.count
        if index == tokens.count {
            currentIndex = index - 1
            narrationFinished = true
            pause()
            closeAudio()
            return
        }
        guard index != currentIndex else { return }
        currentIndex = index
        splitSessionAtChapterBoundaryIfNeeded()
        if unsavedWords >= 20 { flushProgress(keepActive: true) }
    }

    func configureSpeech(voice: String, rate: Double) {
        guard voice != voiceID || rate != speechRate else { return }
        let resume = isPlaying
        pause()
        stopPreview()
        voiceID = voice
        speechRate = rate
        UserDefaults.standard.set(voice, forKey: "speechVoice")
        UserDefaults.standard.set(rate, forKey: "speechRate")
        if resume { play() }
    }

    func previewVoice() {
        speechError = nil
        pause()
        do { try speechPlayer().start(preview: true) }
        catch { speechError = error.localizedDescription }
    }

    func stopPreview() { narrator?.stopPreview() }

    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepDeadline = nil
        guard let minutes else { return }
        sleepDeadline = Date().addingTimeInterval(Double(minutes * 60))
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
            self?.pause()
            self?.closeAudio()
        }
    }

    private func closeAudio() {
        setSleepTimer(minutes: nil)
        narrator?.close()
        narrator = nil
    }

    private func delayNanoseconds(for displayedTokens: [ReadingToken]) -> UInt64 {
        let rampProgress = min(1, Date().timeIntervalSince(firstPlaybackAt ?? Date()) / 120)
        let rampFactor = speedRamping ? 0.7 + 0.3 * rampProgress : 1
        let effectiveWPM = max(10, Double(wpm) * rampFactor)
        let base = 60.0 / effectiveWPM * Double(max(displayedTokens.count, 1))
        guard pacing.enabled, let last = displayedTokens.last else {
            return UInt64(base * 1_000_000_000)
        }
        let trimmed = last.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let punctuation = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\"'\u{2019}\u{201D})]}"))
        var multiplier = 1.0
        if punctuation.hasSuffix(".") || punctuation.hasSuffix("!") || punctuation.hasSuffix("?") || punctuation.hasSuffix("\u{2026}") {
            multiplier = pacing.sentenceMultiplier
        } else if punctuation.hasSuffix(";") || punctuation.hasSuffix(":") {
            multiplier = pacing.clauseMultiplier
        } else if punctuation.hasSuffix(",") {
            multiplier = pacing.commaMultiplier
        }
        if trimmed.count >= 14 { multiplier *= pacing.longWordMultiplier }
        return UInt64(base * multiplier * 1_000_000_000)
    }

    private static func endsSentence(_ word: String) -> Bool {
        let edge = word.reversed().first { !"'\"’”»)]}」』".contains($0) }
        return edge.map { ".!?…。！？".contains($0) } ?? false
    }

    private static func makeParagraphRanges(tokens: [ReadingToken]) -> [Range<Int>] {
        guard !tokens.isEmpty else { return [] }
        var starts = [0]
        for index in tokens.indices.dropFirst() where tokens[index].startsParagraph {
            starts.append(index)
        }
        return starts.indices.map { index in
            let end = index + 1 < starts.count ? starts[index + 1] : tokens.count
            return starts[index]..<end
        }
    }

    private var currentChapterIndex: Int? {
        chapterIndex(containing: currentIndex)
    }

    private func chapterIndex(containing wordIndex: Int) -> Int? {
        guard !chapters.isEmpty else { return nil }
        var lower = 0
        var upper = chapters.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if chapters[middle].startWordIndex <= wordIndex { lower = middle + 1 } else { upper = middle }
        }
        return lower > 0 ? lower - 1 : nil
    }

    private func chapterIdentity(at wordIndex: Int) -> (startWordIndex: Int?, title: String?) {
        guard let index = chapterIndex(containing: wordIndex) else { return (nil, nil) }
        return (chapters[index].startWordIndex, chapters[index].title)
    }

    private static func makeChapterRanges(chapters: [DocumentChapter], tokenCount: Int) -> [Range<Int>] {
        guard tokenCount > 0 else { return chapters.map { _ in 0..<0 } }
        return chapters.indices.map { index in
            let lower = min(max(0, chapters[index].startWordIndex), tokenCount - 1)
            let nextStart = index + 1 < chapters.count ? chapters[index + 1].startWordIndex : tokenCount
            let upper = min(max(lower + 1, nextStart), tokenCount)
            return lower..<upper
        }
    }
}

struct ORPWord: View {
    let word: String
    let font: Font
    let characterSpacing: CGFloat
    let fastPrefix: Bool
    let italic: Bool

    private var pivot: Int {
        let characters = Array(word)
        guard let firstLexicalIndex = characters.firstIndex(where: \.isLetterOrNumber) else { return 0 }
        let lexicalIndices = characters.indices.filter { characters[$0].isLetterOrNumber }
        let lexicalPivot: Int
        switch lexicalIndices.count {
        case 0...1: lexicalPivot = 0
        case 2...5: lexicalPivot = 1
        case 6...9: lexicalPivot = 2
        case 10...13: lexicalPivot = 3
        default: lexicalPivot = 4
        }
        return lexicalIndices.indices.contains(lexicalPivot)
            ? lexicalIndices[lexicalPivot]
            : firstLexicalIndex
    }

    var body: some View {
        let characters = Array(word)
        ORPAlignedLayout(pivot: pivot, characterSpacing: characterSpacing) {
            ForEach(characters.indices, id: \.self) { index in
                character(characters[index], at: index)
                    .lineLimit(1)
                    .minimumScaleFactor(0.1)
            }
        }
        .monospacedDigit()
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(word)
    }

    private func character(_ character: Character, at index: Int) -> Text {
        var text = Text(String(character))
            .font(font.weight(fastPrefix && index < 2 ? .bold : (fastPrefix ? .regular : .semibold)))
        if italic { text = text.italic() }
        if index == pivot { text = text.foregroundColor(.accentColor) }
        return text
    }
}

struct ORPAlignedLayout: Layout {
    let pivot: Int
    let characterSpacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let naturalWidth = sizes.reduce(0) { $0 + $1.width }
            + characterSpacing * CGFloat(max(0, subviews.count - 1))
        let naturalHeight = sizes.map(\.height).max() ?? 0
        return CGSize(
            width: proposal.width ?? naturalWidth,
            height: min(proposal.height ?? naturalHeight, naturalHeight)
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard !subviews.isEmpty else { return }
        let safePivot = min(max(0, pivot), subviews.count - 1)
        let naturalSizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let naturalSpacing = characterSpacing * CGFloat(max(0, subviews.count - 1))
        let naturalWidth = naturalSizes.reduce(0) { $0 + $1.width } + naturalSpacing
        let scale = naturalWidth > 0 ? min(1, bounds.width / naturalWidth) : 1
        let spacing = characterSpacing * scale
        let widths = naturalSizes.map { $0.width * scale }
        let heights = naturalSizes.map { $0.height * scale }
        let prefixWidth = widths[..<safePivot].reduce(0, +) + spacing * CGFloat(safePivot)
        let pivotCenterX = bounds.midX
        var x = pivotCenterX - prefixWidth - widths[safePivot] / 2

        for index in subviews.indices {
            let childProposal = ProposedViewSize(width: widths[index], height: heights[index])
            subviews[index].place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: childProposal
            )
            x += widths[index] + spacing
        }
    }
}

private extension Character {
    var isLetterOrNumber: Bool {
        unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }
}
