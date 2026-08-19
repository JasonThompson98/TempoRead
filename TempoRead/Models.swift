import Foundation

enum BookFormat: String, Codable, CaseIterable, Hashable {
    case epub
    case mobi
    case pdf

    var label: String { rawValue.uppercased() }
}

enum ReadingMode: String, CaseIterable, Identifiable {
    case rsvp = "Single Word"
    case guided = "Guided"
    var id: String { rawValue }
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
}

struct ParsedDocument {
    var title: String
    var author: String?
    var text: String
    var pageCount: Int?
}

struct ReadingToken: Equatable {
    var text: String
    var isEmphasized: Bool
    var startsParagraph: Bool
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
