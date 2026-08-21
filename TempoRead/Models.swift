import Foundation

enum BookFormat: String, Codable, CaseIterable, Hashable {
    case epub
    case mobi
    case pdf

    var label: String { rawValue.uppercased() }
}

enum ReadingMode: String, Codable, CaseIterable, Identifiable {
    case book = "Book"
    case rsvp = "Single Word"
    case guided = "Guided"
    case phrase = "Phrase"
    var id: String { rawValue }

    var isSpeedReading: Bool { self != .book }
    var shortLabel: String {
        switch self {
        case .book: return "Book"
        case .rsvp: return "Word"
        case .guided: return "Guide"
        case .phrase: return "Phrase"
        }
    }
}

enum BookStatus: String, Codable, CaseIterable, Identifiable {
    case wantToRead = "Want to Read"
    case reading = "Reading"
    case finished = "Finished"
    var id: String { rawValue }
}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case system = "System"
    case paper = "Paper"
    case sepia = "Sepia"
    case night = "Night"
    var id: String { rawValue }
}

enum ReaderFont: String, CaseIterable, Identifiable {
    case fast = "Fast Sans"
    case rounded = "Rounded"
    case serif = "Serif"
    case classic = "Classic"
    case monospaced = "Monospaced"
    var id: String { rawValue }
}

enum ReaderOrientationLock: String, CaseIterable, Identifiable {
    case system = "System"
    case portrait = "Portrait"
    case landscape = "Landscape"
    var id: String { rawValue }
}

enum PacingPreset: String, CaseIterable, Identifiable {
    case recommended = "Balanced"
    case smooth = "Smooth"
    case comprehension = "Comprehension"
    case custom = "Custom"
    var id: String { rawValue }

    var label: String { self == .recommended ? "Balanced (Recommended)" : rawValue }
}

struct ReaderPacing: Equatable {
    var enabled: Bool
    var sentenceMultiplier: Double
    var clauseMultiplier: Double
    var commaMultiplier: Double
    var longWordMultiplier: Double
    var imagePauseSeconds: Double

    static let recommended = ReaderPacing(
        enabled: true,
        sentenceMultiplier: 1.75,
        clauseMultiplier: 1.4,
        commaMultiplier: 1.2,
        longWordMultiplier: 1.12,
        imagePauseSeconds: 0.8
    )

    static let smooth = ReaderPacing(
        enabled: true,
        sentenceMultiplier: 1.45,
        clauseMultiplier: 1.25,
        commaMultiplier: 1.12,
        longWordMultiplier: 1.08,
        imagePauseSeconds: 0.55
    )

    static let comprehension = ReaderPacing(
        enabled: true,
        sentenceMultiplier: 2.1,
        clauseMultiplier: 1.65,
        commaMultiplier: 1.35,
        longWordMultiplier: 1.2,
        imagePauseSeconds: 1.0
    )

    static func preset(_ preset: PacingPreset) -> ReaderPacing? {
        switch preset {
        case .recommended: return .recommended
        case .smooth: return .smooth
        case .comprehension: return .comprehension
        case .custom: return nil
        }
    }
}

struct BookRecord: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var author: String?
    var format: BookFormat
    var importedAt: Date
    var lastReadAt: Date?
    var totalWords: Int
    var sourcePageCount: Int?
    var currentWordIndex: Int
    var totalWordsTraversed: Int
    var readingSeconds: Double
    var textFileName: String
    var sourceFileName: String
    var status: BookStatus? = nil
    var collection: String? = nil
    var completedAt: Date? = nil

    var progress: Double {
        guard totalWords > 0, lastReadAt != nil else { return 0 }
        return min(max(Double(currentWordIndex + 1) / Double(totalWords), 0), 1)
    }

    var progressPercent: Int { Int((progress * 100).rounded()) }

    var pageCount: Int {
        sourcePageCount ?? max(1, Int(ceil(Double(totalWords) / 250.0)))
    }

    var pagesRead: Double { progress * Double(pageCount) }

    var averageWPM: Int {
        guard readingSeconds > 1 else { return 0 }
        return Int((Double(totalWordsTraversed) / readingSeconds * 60.0).rounded())
    }

    var remainingWords: Int { max(0, totalWords - currentWordIndex) }

    var positionLabel: String {
        guard lastReadAt != nil else { return "Not started" }
        return "\((currentWordIndex + 1).formatted()) / \(totalWords.formatted()) words"
    }

    var effectiveStatus: BookStatus {
        if completedAt != nil || progress >= 1 { return .finished }
        if lastReadAt != nil { return .reading }
        return status ?? .wantToRead
    }
}

struct ParsedDocument {
    var title: String
    var author: String?
    var text: String
    var pageCount: Int?
    var chapters: [ParsedChapter]
    var coverData: Data?
    var images: [ParsedImage]

    init(
        title: String,
        author: String?,
        text: String,
        pageCount: Int?,
        chapters: [ParsedChapter] = [],
        coverData: Data? = nil,
        images: [ParsedImage] = []
    ) {
        self.title = title
        self.author = author
        self.text = text
        self.pageCount = pageCount
        self.chapters = chapters
        self.coverData = coverData
        self.images = images
    }
}

struct ParsedChapter {
    var title: String
    var startWordIndex: Int
}

struct ParsedImage {
    var data: Data
    var altText: String?
    var anchorWordIndex: Int
}

struct ReadingToken: Codable, Equatable {
    var text: String
    var isEmphasized: Bool
    var isItalic: Bool?
    var startsParagraph: Bool

    var italicized: Bool { isItalic ?? false }
    var attachesToPrevious: Bool { Self.isTrailingPunctuation(text) }

    static func isTrailingPunctuation(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let punctuation = CharacterSet(charactersIn: ",.;:!?\u{2026}%)]}\u{00BB}\u{201D}\u{2019}")
        return value.unicodeScalars.allSatisfy(punctuation.contains)
    }

    static func joinedText<S: Sequence>(_ tokens: S) -> String where S.Element == ReadingToken {
        tokens.reduce(into: "") { result, token in
            if !result.isEmpty, !token.attachesToPrevious { result.append(" ") }
            result.append(contentsOf: token.text)
        }
    }
}

struct DocumentChapter: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var startWordIndex: Int
}

struct DocumentImage: Identifiable, Codable, Equatable {
    var id: UUID
    var assetFileName: String
    var altText: String?
    var anchorWordIndex: Int
}

enum ReaderContentBlock: Identifiable, Equatable {
    case text(id: String, range: Range<Int>)
    case image(DocumentImage)

    var id: String {
        switch self {
        case .text(let id, _): return id
        case .image(let image): return "image-\(image.id.uuidString)"
        }
    }
}

struct BookDocument: Codable, Equatable {
    var tokens: [ReadingToken]
    var chapters: [DocumentChapter]
    var images: [DocumentImage]?

    var inlineImages: [DocumentImage] { images ?? [] }

    static func build(
        text: String,
        parsedChapters: [ParsedChapter] = [],
        images: [DocumentImage] = []
    ) -> BookDocument {
        let tokens = TextTools.readingTokens(from: text)
        var chapters = parsedChapters.map {
            DocumentChapter(id: UUID(), title: $0.title, startWordIndex: min(max(0, $0.startWordIndex), max(tokens.count - 1, 0)))
        }

        if chapters.isEmpty {
            chapters = TextTools.inferredChapters(from: tokens)
        }
        if chapters.first?.startWordIndex != 0 {
            chapters.insert(DocumentChapter(id: UUID(), title: "Beginning", startWordIndex: 0), at: 0)
        }
        return BookDocument(tokens: tokens, chapters: chapters, images: images)
    }
}

enum AnnotationKind: String, Codable, CaseIterable {
    case bookmark
    case highlight
    case note
}

struct ReadingAnnotation: Identifiable, Codable, Equatable {
    var id: UUID
    var bookID: UUID
    var kind: AnnotationKind
    var startWordIndex: Int
    var endWordIndex: Int
    var colorName: String
    var note: String?
    var excerpt: String
    var createdAt: Date
}

struct ReadingSession: Identifiable, Codable, Equatable {
    var id: UUID
    var bookID: UUID
    var startedAt: Date
    var endedAt: Date
    var wordsRead: Int
    var readingSeconds: Double
    var mode: ReadingMode
    var chapterStartWordIndex: Int? = nil
    var chapterTitle: String? = nil

    var averageWPM: Int {
        guard readingSeconds > 1 else { return 0 }
        return Int((Double(wordsRead) / readingSeconds * 60).rounded())
    }
}

struct ChapterReadingMetrics: Identifiable, Equatable {
    var bookID: UUID
    var chapterStartWordIndex: Int
    var chapterTitle: String
    var wordsRead: Int
    var readingSeconds: Double
    var sessionCount: Int
    var lastReadAt: Date?

    var id: String { "\(bookID.uuidString)-\(chapterStartWordIndex)" }
    var averageWPM: Int {
        guard readingSeconds > 1 else { return 0 }
        return Int((Double(wordsRead) / readingSeconds * 60).rounded())
    }
}

struct ComprehensionCheck: Identifiable, Codable, Equatable {
    var id: UUID
    var bookID: UUID
    var wordIndex: Int
    var rating: Int
    var createdAt: Date
}

struct ReaderActivity: Codable {
    var sessions: [ReadingSession] = []
    var annotations: [ReadingAnnotation] = []
    var comprehensionChecks: [ComprehensionCheck] = []
}

struct AggregateMetrics {
    var totalWords: Int
    var totalSeconds: Double
    var pagesRead: Double
    var booksStarted: Int

    var averageWPM: Int {
        guard totalSeconds > 1 else { return 0 }
        return Int((Double(totalWords) / totalSeconds * 60.0).rounded())
    }
}

enum ReaderError: LocalizedError {
    case unsupportedFormat
    case emptyDocument
    case invalidEPUB
    case invalidMOBI
    case encryptedMOBI
    case unreadablePDF
    case fileAccess

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return "TempoRead supports EPUB, MOBI, and PDF files."
        case .emptyDocument: return "No readable text was found in this document."
        case .invalidEPUB: return "This EPUB could not be parsed."
        case .invalidMOBI: return "This MOBI file could not be parsed."
        case .encryptedMOBI: return "DRM-protected MOBI files are not supported."
        case .unreadablePDF: return "This PDF has no extractable text. Scanned-image PDFs need OCR before importing."
        case .fileAccess: return "TempoRead could not access that file."
        }
    }
}
