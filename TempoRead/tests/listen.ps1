$ErrorActionPreference = 'Stop'
# Run the production engine on Windows with stand-ins for iOS audio, UI and disk I/O.
function Read-ReaderSource([string]$file) {
    (Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot "..\$file.swift")).Replace('import Foundation', '')
}
$engine = (Read-ReaderSource ReaderEngine).Split([string[]]@('struct ORPWord:'), [StringSplitOptions]::None)[0].Replace('import SwiftUI', '')
# Only run synchronous callbacks. The Windows JIT cannot load swift_Concurrency.
$engine = $engine.Replace('@MainActor', '').Replace('Task<Void, Never>', 'Task').Replace('try await Task.sleep', 'try Task.sleep').Replace('try? await Task.sleep', 'try? Task.sleep')
$stubs = @'
struct Task {
    init(_ body: @escaping () -> Void) {}
    static var isCancelled: Bool { false }
    static func sleep(nanoseconds: UInt64) throws {}
    static func sleep(for duration: Duration) throws {}
    func cancel() {}
}
// The Windows Swift interpreter can run the standard library without the MSVC SDK.
typealias Data = [UInt8]
typealias LocalizedError = Error
struct UUID: Codable, Hashable { var uuidString = "" }
struct Date: Codable, Hashable, Comparable {
    var seconds = 0.0
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.seconds < rhs.seconds }
    func addingTimeInterval(_ delta: Double) -> Date { Date(seconds: seconds + delta) }
    func timeIntervalSince(_ date: Date) -> Double { seconds - date.seconds }
}
enum ProcessInfo { static let processInfo = (systemUptime: 0.0, unused: 0) }
struct CharacterSet {
    var charactersIn: String
    func contains(_ scalar: Unicode.Scalar) -> Bool { charactersIn.unicodeScalars.contains(scalar) }
    static var whitespacesAndNewlines: Self { Self(charactersIn: " ") }
}
extension String { func trimmingCharacters(in set: CharacterSet) -> String { self } }
extension Int { func formatted() -> String { String(self) } }
extension Error { var localizedDescription: String { String(describing: self) } }
func ceil(_ value: Double) -> Double { value.rounded(.up) }
struct UserDefaults {
    static let standard = Self()
    func object(forKey: String) -> Any? { nil }
    func string(forKey: String) -> String? { nil }
    func set(_ value: Any, forKey: String) {}
}
protocol ObservableObject {}
@propertyWrapper struct Published<Value> { var wrappedValue: Value }
enum TextTools {
    static func readingTokens(from: String) -> [ReadingToken] { [] }
    static func inferredChapters(from: [ReadingToken]) -> [DocumentChapter] { [] }
}
class LibraryStore {
    var sessions: [ReadingSession] = []
    var saved = 0
    func book(id: UUID) -> BookRecord? { nil }
    func addSession(_ session: ReadingSession) {
        if session.wordsRead > 0 || session.readingSeconds >= 1 { sessions.append(session) }
    }
    func setPosition(bookID: UUID, currentWordIndex: Int) { saved = currentWordIndex }
    func updateProgress(bookID: UUID, currentWordIndex: Int, wordsTraversedDelta: Int, readingSecondsDelta: Double) {
        saved = currentWordIndex
    }
}
class SpeechPlayer {
    init(engine: ReaderEngine) {}
    func start(preview: Bool = false) throws {}
    func stop() {}
    func stopPreview() {}
    func close() {}
}
'@
$checks = @'
func checkListening() {
    let words = ["Hi", ",", "\u{1f469}\u{200d}\u{1f680}", "caf\u{e9}", "Second", "page", "Final"]
    let tokens = words.enumerated().map {
        ReadingToken(text: $0.element, isEmphasized: false, startsParagraph: $0.offset == 6)
    }
    let book = BookRecord(id: UUID(), title: "Test", format: .epub, importedAt: Date(), totalWords: tokens.count,
                          currentWordIndex: 0, totalWordsTraversed: 0, readingSeconds: 0, textFileName: "", sourceFileName: "")
    let doc = BookDocument(tokens: tokens, chapters: [
        DocumentChapter(id: UUID(), title: "One", startWordIndex: 0),
        DocumentChapter(id: UUID(), title: "Two", startWordIndex: 4)
    ])
    let store = LibraryStore()
    let engine = ReaderEngine(book: book, document: doc, store: store, wpm: 300)
    let first = engine.passage(at: 0)!
    precondition(first.text == "Hi, \(words[2]) \(words[3])")
    precondition(first.token(at: 4) == 2 && first.token(at: 10) == 3 && first.token(at: 14) == nil)
    precondition(engine.passage(at: 4)?.text == "Second page")
    precondition(engine.passage(at: 7) == nil)
    let long = Array(repeating: tokens[0], count: 500)
    precondition(SpeechPassage(tokens: long, from: 15, until: 500).indices == 15..<135)
    engine.mode = .listen
    engine.previewVoice()
    precondition(!engine.isPlaying && store.sessions.isEmpty)
    engine.play()
    engine.speechAdvanced(to: 0)
    engine.speechAdvanced(to: 3)
    engine.speechAdvanced(to: 2)
    precondition(engine.currentIndex == 3)
    engine.setReaderActive(false)
    precondition(engine.isPlaying)
    precondition(engine.pendingListening.words == 1)
    engine.speechAdvanced(to: 4)
    engine.speechAdvanced(to: 5)
    engine.pause()
    precondition(engine.pendingListening.words == 0)
    precondition(store.sessions.map(\.wordsRead) == [2, 1])
    precondition(store.sessions.map(\.chapterTitle) == ["One", "Two"])
    precondition(store.sessions.allSatisfy { $0.mode == .listen && $0.playbackWords == 0 && $0.playbackSeconds == 0 })
    precondition(store.saved == 5)
    engine.play()
    engine.jump(by: 25)
    precondition(engine.isPlaying && engine.currentIndex == 6)
    engine.speechAdvanced(to: 6)
    engine.speechAdvanced(to: 7)
    precondition(!engine.isPlaying && store.saved == 6 && store.sessions.last?.wordsRead == 1)
    engine.play()
    precondition(engine.currentIndex == 0)
    engine.setSleepTimer(minutes: 5)
    engine.mode = .guided
    precondition(!engine.isPlaying && engine.sleepDeadline == nil)
    engine.speechAdvanced(to: 4)
    precondition(engine.currentIndex == 0 && engine.wpm == 300)
    engine.finishSession()
    precondition(store.sessions.count == 3)
    let sentences = ["First", "line.\"", "Second", "line！", "End"]
    let sentenceTokens = sentences.enumerated().map {
        ReadingToken(text: $0.element, isEmphasized: false, startsParagraph: $0.offset == 4)
    }
    let sentenceEngine = ReaderEngine(book: book, document: BookDocument(tokens: sentenceTokens, chapters: []),
                                      store: store, wpm: 300)
    sentenceEngine.listen(from: 3)
    precondition(sentenceEngine.mode == .listen && sentenceEngine.isPlaying && sentenceEngine.currentIndex == 3)
    sentenceEngine.skipSentence(forward: false)
    precondition(sentenceEngine.currentIndex == 2)
    sentenceEngine.skipSentence(forward: false)
    precondition(sentenceEngine.currentIndex == 0)
    sentenceEngine.skipSentence(forward: true)
    sentenceEngine.skipSentence(forward: true)
    sentenceEngine.skipSentence(forward: true)
    precondition(sentenceEngine.currentIndex == 4)
    print("Listen checks passed.")
}
checkListening()
'@
$script = Join-Path ([IO.Path]::GetTempPath()) ("listen-" + [guid]::NewGuid().ToString() + ".swift")
try {
    @($stubs, (Read-ReaderSource BookReadingTracker), (Read-ReaderSource Models), (Read-ReaderSource SpeechPassage), $engine, $checks) -join [Environment]::NewLine |
        Set-Content -LiteralPath $script -Encoding UTF8
    $options = @('-swift-version', '5')
    if ($IsWindows -or $env:OS -eq 'Windows_NT') { $options += @('-O', '-Xfrontend', '-disable-stack-protector') }
    & swift @options $script
    if ($LASTEXITCODE -ne 0) { throw "Listen checks exited with $LASTEXITCODE." }
} finally {
    if (Test-Path -LiteralPath $script) { Remove-Item -LiteralPath $script }
}
