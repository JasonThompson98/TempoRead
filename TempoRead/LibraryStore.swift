import Foundation
import UIKit

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var books: [BookRecord] = []
    @Published private(set) var activity = ReaderActivity()
    @Published private(set) var coverImages: [UUID: UIImage] = [:]
    @Published private(set) var inlineImageCache: [String: UIImage] = [:]
    @Published var isImporting = false
    @Published var importStatus: String?
    @Published var importError: String?

    private let fileManager = FileManager.default

    init() {
        load()
    }

    var aggregateMetrics: AggregateMetrics { readingMetrics() }

    func readingMetrics(for bookID: UUID? = nil) -> AggregateMetrics {
        var totals = AggregateMetrics()
        for session in activity.sessions where bookID == nil || session.bookID == bookID {
            totals.playback.words += session.playbackWords
            totals.playback.seconds += session.playbackSeconds
            totals.estimatedBookWords += session.estimatedBookWords
            if session.mode == .listen {
                totals.listening.words += session.wordsRead
                totals.listening.seconds += session.readingSeconds
            }
        }
        for book in books where bookID == nil || book.id == bookID {
            totals.totalSeconds += book.readingSeconds
        }
        return totals
    }

    func calibratedBookPace(fallback: Int) -> Int {
        let samples = activity.sessions.reversed().lazy
            .flatMap { ($0.bookReadingEstimate?.paceSamples ?? []).reversed() }
            .prefix(15)
        return BookReadingTracker.calibratedPace(samples: Array(samples), fallback: fallback)
    }

    func book(id: UUID) -> BookRecord? { books.first { $0.id == id } }

    func text(for book: BookRecord) throws -> String {
        try String(contentsOf: textsDirectory.appendingPathComponent(book.textFileName), encoding: .utf8)
    }

    func document(for book: BookRecord) throws -> BookDocument {
        let url = documentsDirectory.appendingPathComponent("\(book.id.uuidString).json")
        if let data = try? Data(contentsOf: url),
           let document = try? JSONDecoder().decode(BookDocument.self, from: data) {
            return document
        }
        let document = BookDocument.build(text: try text(for: book))
        try? saveDocument(document, bookID: book.id)
        return document
    }

    func coverImage(for book: BookRecord) -> UIImage? {
        coverImages[book.id]
    }

    func inlineImage(_ image: DocumentImage, bookID: UUID) -> UIImage? {
        inlineImageCache[inlineImageKey(bookID: bookID, fileName: image.assetFileName)]
    }

    func annotations(for bookID: UUID) -> [ReadingAnnotation] {
        activity.annotations.filter { $0.bookID == bookID }.sorted { $0.startWordIndex < $1.startWordIndex }
    }

    func sessions(for bookID: UUID? = nil) -> [ReadingSession] {
        guard let bookID else { return activity.sessions }
        return activity.sessions.filter { $0.bookID == bookID }
    }

    func chapterMetrics(for bookID: UUID) -> [ChapterReadingMetrics] {
        var totals: [Int: ChapterReadingMetrics] = [:]
        for session in activity.sessions where session.bookID == bookID {
            guard let chapterStart = session.chapterStartWordIndex else { continue }
            var metrics = totals[chapterStart] ?? ChapterReadingMetrics(
                bookID: bookID,
                chapterStartWordIndex: chapterStart,
                chapterTitle: session.chapterTitle ?? "Chapter",
                readingSeconds: 0,
                sessionCount: 0,
                lastReadAt: nil
            )
            metrics.readingSeconds += max(0, session.readingSeconds)
            metrics.playback.words += session.playbackWords
            metrics.playback.seconds += session.playbackSeconds
            metrics.sessionCount += 1
            metrics.lastReadAt = max(metrics.lastReadAt ?? session.endedAt, session.endedAt)
            if let title = session.chapterTitle, !title.isEmpty { metrics.chapterTitle = title }
            totals[chapterStart] = metrics
        }
        return totals.values.sorted { $0.chapterStartWordIndex < $1.chapterStartWordIndex }
    }

    func resetReadingStats(for bookID: UUID) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].totalWordsTraversed = 0
        books[index].readingSeconds = 0
        activity.sessions.removeAll { $0.bookID == bookID }
        saveActivity()
        save()
    }

    func resetLifetimeReadingStats() {
        for index in books.indices {
            books[index].totalWordsTraversed = 0
            books[index].readingSeconds = 0
        }
        activity.sessions.removeAll()
        saveActivity()
        save()
    }

    func addAnnotation(
        bookID: UUID,
        kind: AnnotationKind,
        range: ClosedRange<Int>,
        excerpt: String,
        note: String? = nil,
        colorName: String = "yellow"
    ) {
        activity.annotations.append(ReadingAnnotation(
            id: UUID(), bookID: bookID, kind: kind,
            startWordIndex: range.lowerBound, endWordIndex: range.upperBound,
            colorName: colorName, note: note, excerpt: excerpt, createdAt: Date()
        ))
        saveActivity()
    }

    func deleteAnnotation(_ annotation: ReadingAnnotation) {
        activity.annotations.removeAll { $0.id == annotation.id }
        saveActivity()
    }

    func addSession(_ session: ReadingSession) {
        guard session.readingSeconds >= 1 || session.wordsRead > 0 || session.bookReadingEstimate != nil else { return }
        if session.mode == .book, session.readingSeconds >= 1,
           let index = books.firstIndex(where: { $0.id == session.bookID }) {
            books[index].readingSeconds += session.readingSeconds
            books[index].lastReadAt = session.endedAt
            if books[index].status != .finished { books[index].status = .reading }
            save()
        }
        activity.sessions.append(session)
        saveActivity()
    }

    func setStatus(_ status: BookStatus, for bookID: UUID) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].status = status
        books[index].completedAt = status == .finished ? (books[index].completedAt ?? Date()) : nil
        save()
    }

    func setCollection(_ collection: String?, for bookID: UUID) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        let cleaned = collection?.trimmingCharacters(in: .whitespacesAndNewlines)
        books[index].collection = cleaned?.isEmpty == false ? cleaned : nil
        save()
    }

    var collections: [String] {
        Array(Set(books.compactMap(\.collection))).sorted()
    }

    func readingSeconds(on date: Date, calendar: Calendar = .current) -> Double {
        activity.sessions.filter { calendar.isDate($0.startedAt, inSameDayAs: date) }
            .reduce(0) { $0 + $1.readingSeconds }
    }

    var currentStreak: Int {
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: Date())
        if readingSeconds(on: day) < 1, let previous = calendar.date(byAdding: .day, value: -1, to: day) {
            day = previous
        }
        var count = 0
        while readingSeconds(on: day) >= 1 {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    func importDocument(from externalURL: URL) async {
        await importDocuments(from: [externalURL])
    }

    func importDocuments(from externalURLs: [URL]) async {
        guard !externalURLs.isEmpty, !isImporting else { return }
        isImporting = true
        importStatus = externalURLs.count == 1 ? "Preparing your book…" : "Preparing 1 of \(externalURLs.count)…"
        importError = nil
        defer {
            isImporting = false
            importStatus = nil
        }

        var failures: [String] = []
        for (index, url) in externalURLs.enumerated() {
            if externalURLs.count > 1 {
                importStatus = "Preparing \(index + 1) of \(externalURLs.count)…"
            }

            do {
                try await importDocumentFile(from: url)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                failures.append("\(url.lastPathComponent): \(message)")
            }
        }

        if !failures.isEmpty {
            importError = failures.joined(separator: "\n")
        }
    }

    private func importDocumentFile(from externalURL: URL) async throws {
        let format = try Self.format(for: externalURL)
        try ensureDirectories()

        let scoped = externalURL.startAccessingSecurityScopedResource()
        defer { if scoped { externalURL.stopAccessingSecurityScopedResource() } }

        let id = UUID()
        let localSource = sourcesDirectory
            .appendingPathComponent(id.uuidString)
            .appendingPathExtension(externalURL.pathExtension.lowercased())
        let textFileName = "\(id.uuidString).txt"
        let textURL = textsDirectory.appendingPathComponent(textFileName)
        let documentURL = documentsDirectory.appendingPathComponent("\(id.uuidString).json")
        let coverURL = coversDirectory.appendingPathComponent("\(id.uuidString).cover")
        let inlineAssetDirectory = inlineAssetsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)

        do {
            if fileManager.fileExists(atPath: localSource.path) {
                try fileManager.removeItem(at: localSource)
            }
            do {
                try fileManager.copyItem(at: externalURL, to: localSource)
            } catch {
                throw ReaderError.fileAccess
            }

            let parsed = try await Task.detached(priority: .userInitiated) {
                try DocumentParser.parse(url: localSource, format: format)
            }.value

            let normalized = TextTools.normalize(parsed.text)
            try fileManager.createDirectory(at: inlineAssetDirectory, withIntermediateDirectories: true)
            var documentImages: [DocumentImage] = []
            for parsedImage in parsed.images {
                let imageID = UUID()
                let fileName = "\(imageID.uuidString).asset"
                try parsedImage.data.write(to: inlineAssetDirectory.appendingPathComponent(fileName), options: .atomic)
                let documentImage = DocumentImage(
                    id: imageID,
                    assetFileName: fileName,
                    altText: parsedImage.altText,
                    anchorWordIndex: parsedImage.anchorWordIndex
                )
                documentImages.append(documentImage)
                if let image = UIImage(data: parsedImage.data) {
                    inlineImageCache[inlineImageKey(bookID: id, fileName: fileName)] = image
                }
            }
            let document = BookDocument.build(
                text: normalized,
                parsedChapters: parsed.chapters,
                images: documentImages
            )
            guard !document.tokens.isEmpty else { throw ReaderError.emptyDocument }

            try normalized.write(to: textURL, atomically: true, encoding: .utf8)
            try saveDocument(document, bookID: id)
            if let coverData = parsed.coverData {
                try coverData.write(to: coverURL, options: .atomic)
                if let image = UIImage(data: coverData) { coverImages[id] = image }
            }

            let book = BookRecord(
                id: id,
                title: parsed.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? externalURL.deletingPathExtension().lastPathComponent
                    : parsed.title,
                author: parsed.author,
                format: format,
                importedAt: Date(),
                lastReadAt: nil,
                totalWords: document.tokens.count,
                sourcePageCount: parsed.pageCount,
                currentWordIndex: 0,
                totalWordsTraversed: 0,
                readingSeconds: 0,
                textFileName: textFileName,
                sourceFileName: externalURL.lastPathComponent
            )
            books.insert(book, at: 0)
            save()
        } catch {
            try? fileManager.removeItem(at: localSource)
            try? fileManager.removeItem(at: textURL)
            try? fileManager.removeItem(at: documentURL)
            try? fileManager.removeItem(at: coverURL)
            try? fileManager.removeItem(at: inlineAssetDirectory)
            inlineImageCache = inlineImageCache.filter { !$0.key.hasPrefix("\(id.uuidString)/") }
            throw error
        }
    }

    func updateProgress(bookID: UUID, currentWordIndex: Int, wordsTraversedDelta: Int, readingSecondsDelta: Double) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].currentWordIndex = min(max(0, currentWordIndex), max(books[index].totalWords - 1, 0))
        books[index].totalWordsTraversed += max(0, wordsTraversedDelta)
        books[index].readingSeconds += max(0, readingSecondsDelta)
        books[index].lastReadAt = Date()
        books[index].status = .reading
        if books[index].currentWordIndex >= books[index].totalWords - 1 {
            books[index].status = .finished
            books[index].completedAt = books[index].completedAt ?? Date()
        }
        save()
    }

    func setPosition(bookID: UUID, currentWordIndex: Int) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].currentWordIndex = min(max(0, currentWordIndex), max(books[index].totalWords - 1, 0))
        books[index].lastReadAt = Date()
        if books[index].status != .finished { books[index].status = .reading }
        save()
    }

    func delete(_ book: BookRecord) {
        books.removeAll { $0.id == book.id }
        try? fileManager.removeItem(at: textsDirectory.appendingPathComponent(book.textFileName))
        try? fileManager.removeItem(at: documentsDirectory.appendingPathComponent("\(book.id.uuidString).json"))
        try? fileManager.removeItem(at: coversDirectory.appendingPathComponent("\(book.id.uuidString).cover"))
        try? fileManager.removeItem(at: inlineAssetsDirectory.appendingPathComponent(book.id.uuidString, isDirectory: true))
        coverImages.removeValue(forKey: book.id)
        inlineImageCache = inlineImageCache.filter { !$0.key.hasPrefix("\(book.id.uuidString)/") }
        activity.annotations.removeAll { $0.bookID == book.id }
        activity.sessions.removeAll { $0.bookID == book.id }
        let sourceBase = sourcesDirectory.appendingPathComponent(book.id.uuidString)
        if let files = try? fileManager.contentsOfDirectory(at: sourcesDirectory, includingPropertiesForKeys: nil) {
            for url in files where url.deletingPathExtension().lastPathComponent == sourceBase.lastPathComponent {
                try? fileManager.removeItem(at: url)
            }
        }
        saveActivity()
        save()
    }

    private var rootDirectory: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("TempoRead", isDirectory: true)
    }
    private var textsDirectory: URL { rootDirectory.appendingPathComponent("Texts", isDirectory: true) }
    private var sourcesDirectory: URL { rootDirectory.appendingPathComponent("Sources", isDirectory: true) }
    private var documentsDirectory: URL { rootDirectory.appendingPathComponent("Documents", isDirectory: true) }
    private var coversDirectory: URL { rootDirectory.appendingPathComponent("Covers", isDirectory: true) }
    private var inlineAssetsDirectory: URL { rootDirectory.appendingPathComponent("InlineAssets", isDirectory: true) }
    private var metadataURL: URL { rootDirectory.appendingPathComponent("library.json") }
    private var activityURL: URL { rootDirectory.appendingPathComponent("activity.json") }

    private func ensureDirectories() throws {
        try fileManager.createDirectory(at: textsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: sourcesDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: documentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: coversDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: inlineAssetsDirectory, withIntermediateDirectories: true)
    }

    private func load() {
        do {
            try ensureDirectories()
            let data = try Data(contentsOf: metadataURL)
            books = try JSONDecoder().decode([BookRecord].self, from: data)
        } catch {
            books = []
        }
        if let data = try? Data(contentsOf: activityURL),
           let savedActivity = try? JSONDecoder().decode(ReaderActivity.self, from: data) {
            activity = savedActivity
        }
        for book in books {
            let url = coversDirectory.appendingPathComponent("\(book.id.uuidString).cover")
            if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                coverImages[book.id] = image
            }
            let documentURL = documentsDirectory.appendingPathComponent("\(book.id.uuidString).json")
            if let documentData = try? Data(contentsOf: documentURL),
               let document = try? JSONDecoder().decode(BookDocument.self, from: documentData) {
                for documentImage in document.inlineImages {
                    let assetURL = inlineAssetsDirectory
                        .appendingPathComponent(book.id.uuidString, isDirectory: true)
                        .appendingPathComponent(documentImage.assetFileName)
                    if let data = try? Data(contentsOf: assetURL), let image = UIImage(data: data) {
                        inlineImageCache[inlineImageKey(bookID: book.id, fileName: documentImage.assetFileName)] = image
                    }
                }
            }
        }
    }

    private func save() {
        do {
            try ensureDirectories()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(books)
            try data.write(to: metadataURL, options: .atomic)
        } catch {
            print("TempoRead metadata save failed: \(error)")
        }
    }

    private func saveDocument(_ document: BookDocument, bookID: UUID) throws {
        try ensureDirectories()
        let data = try JSONEncoder().encode(document)
        try data.write(to: documentsDirectory.appendingPathComponent("\(bookID.uuidString).json"), options: .atomic)
    }

    private func saveActivity() {
        do {
            try ensureDirectories()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(activity).write(to: activityURL, options: .atomic)
        } catch {
            print("TempoRead activity save failed: \(error)")
        }
    }

    private func inlineImageKey(bookID: UUID, fileName: String) -> String {
        "\(bookID.uuidString)/\(fileName)"
    }

    static func format(for url: URL) throws -> BookFormat {
        switch url.pathExtension.lowercased() {
        case "epub": return .epub
        case "mobi": return .mobi
        case "pdf": return .pdf
        default: throw ReaderError.unsupportedFormat
        }
    }
}
