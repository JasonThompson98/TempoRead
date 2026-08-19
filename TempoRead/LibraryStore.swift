import Foundation
import UIKit

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var books: [BookRecord] = []
    @Published private(set) var activity = ReaderActivity()
    @Published private(set) var coverImages: [UUID: UIImage] = [:]
    @Published private(set) var inlineImageCache: [String: UIImage] = [:]
    @Published private(set) var isLoading = true
    @Published var isImporting = false
    @Published var importStatus: String?
    @Published var importError: String?

    private let persistence: LibraryPersistence
    private var persistenceTask: Task<Void, Never>?
    private var stateSaveRequested = false
    private var pendingDeletions: [BookRecord] = []
    private var loadWaiters: [CheckedContinuation<Void, Never>] = []

    init(persistence: LibraryPersistence = LibraryPersistence()) {
        self.persistence = persistence
        Task { await self.load() }
    }

    var aggregateMetrics: AggregateMetrics {
        let metrics = activity.sessions.reduce(into: BookMetrics(wordsRead: 0, readingSeconds: 0)) {
            $0.wordsRead += $1.wordsRead
            $0.readingSeconds += $1.readingSeconds
        }
        return AggregateMetrics(
            totalWords: metrics.wordsRead,
            totalSeconds: metrics.readingSeconds,
            pagesRead: books.reduce(0) { $0 + $1.pagesRead },
            booksStarted: books.filter { $0.lastReadAt != nil }.count
        )
    }

    func metrics(for bookID: UUID) -> BookMetrics {
        activity.sessions.lazy.filter { $0.bookID == bookID }
            .reduce(into: BookMetrics(wordsRead: 0, readingSeconds: 0)) {
                $0.wordsRead += $1.wordsRead
                $0.readingSeconds += $1.readingSeconds
            }
    }

    func book(id: UUID) -> BookRecord? { books.first { $0.id == id } }

    func document(for book: BookRecord) async throws -> BookDocument {
        try await persistence.document(for: book)
    }

    func waitUntilLoaded() async {
        guard isLoading else { return }
        await withCheckedContinuation { continuation in loadWaiters.append(continuation) }
    }

    func coverImage(for book: BookRecord) -> UIImage? { coverImages[book.id] }

    func inlineImage(_ image: DocumentImage, bookID: UUID) -> UIImage? {
        inlineImageCache[inlineImageKey(bookID: bookID, fileName: image.assetFileName)]
    }

    func annotations(for bookID: UUID) -> [ReadingAnnotation] {
        activity.annotations.filter { $0.bookID == bookID }.sorted { $0.startWordIndex < $1.startWordIndex }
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
        queueStateSave()
    }

    func deleteAnnotation(_ annotation: ReadingAnnotation) {
        activity.annotations.removeAll { $0.id == annotation.id }
        queueStateSave()
    }

    func addComprehensionCheck(bookID: UUID, wordIndex: Int, rating: Int) {
        activity.comprehensionChecks.append(ComprehensionCheck(
            id: UUID(), bookID: bookID, wordIndex: wordIndex,
            rating: min(max(rating, 1), 5), createdAt: Date()
        ))
        queueStateSave()
    }

    func setStatus(_ status: BookStatus, for bookID: UUID) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].status = status
        books[index].completedAt = status == .finished ? (books[index].completedAt ?? Date()) : nil
        queueStateSave()
    }

    func setCollection(_ collection: String?, for bookID: UUID) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        let cleaned = collection?.trimmingCharacters(in: .whitespacesAndNewlines)
        books[index].collection = cleaned?.isEmpty == false ? cleaned : nil
        queueStateSave()
    }

    var collections: [String] { Array(Set(books.compactMap(\.collection))).sorted() }

    func readingSeconds(on date: Date, calendar: Calendar = .current) -> Double {
        activity.sessions.reduce(0) {
            calendar.isDate($1.startedAt, inSameDayAs: date) ? $0 + $1.readingSeconds : $0
        }
    }

    var currentStreak: Int {
        let calendar = Calendar.current
        let activeDays = Set(activity.sessions.compactMap { session -> Date? in
            guard session.readingSeconds >= 1 else { return nil }
            return calendar.startOfDay(for: session.startedAt)
        })
        var day = calendar.startOfDay(for: Date())
        if !activeDays.contains(day), let previous = calendar.date(byAdding: .day, value: -1, to: day) { day = previous }
        var count = 0
        while activeDays.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    func importDocument(from externalURL: URL) async { await importDocuments(from: [externalURL]) }

    func importDocuments(from externalURLs: [URL]) async {
        await waitUntilLoaded()
        guard !externalURLs.isEmpty, !isImporting else { return }
        isImporting = true
        importStatus = externalURLs.count == 1 ? "Preparing your book…" : "Preparing 1 of \(externalURLs.count)…"
        importError = nil
        defer { isImporting = false; importStatus = nil }

        var failures: [String] = []
        for (index, url) in externalURLs.enumerated() {
            if externalURLs.count > 1 { importStatus = "Preparing \(index + 1) of \(externalURLs.count)…" }
            do {
                try await importDocumentFile(from: url)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                failures.append("\(url.lastPathComponent): \(message)")
            }
        }
        if !failures.isEmpty { importError = failures.joined(separator: "\n") }
    }

    private func importDocumentFile(from externalURL: URL) async throws {
        let format = try Self.format(for: externalURL)
        let scoped = externalURL.startAccessingSecurityScopedResource()
        defer { if scoped { externalURL.stopAccessingSecurityScopedResource() } }

        let id = UUID()
        let textFileName = "\(id.uuidString).txt"
        do {
            let localSource = try await persistence.copySource(
                from: externalURL,
                bookID: id,
                pathExtension: externalURL.pathExtension
            )
            let imported = try await Task.detached(priority: .userInitiated) {
                let parsed = try DocumentParser.parse(url: localSource, format: format)
                return (parsed, TextTools.normalize(parsed.text))
            }.value
            let parsed = imported.0
            let normalized = imported.1
            var assets: [String: Data] = [:]
            var documentImages: [DocumentImage] = []
            for parsedImage in parsed.images {
                let imageID = UUID()
                let fileName = "\(imageID.uuidString).asset"
                assets[fileName] = parsedImage.data
                documentImages.append(DocumentImage(
                    id: imageID,
                    assetFileName: fileName,
                    altText: parsedImage.altText,
                    anchorWordIndex: parsedImage.anchorWordIndex
                ))
            }
            let document = BookDocument.build(tokens: parsed.tokens, parsedChapters: parsed.chapters, images: documentImages)
            guard !document.tokens.isEmpty else { throw ReaderError.emptyDocument }

            try await persistence.commitImport(
                bookID: id,
                normalizedText: normalized,
                textFileName: textFileName,
                document: document,
                coverData: parsed.coverData,
                inlineAssets: assets
            )
            if let coverData = parsed.coverData, let image = UIImage(data: coverData) { coverImages[id] = image }
            for image in documentImages {
                if let data = assets[image.assetFileName], let rendered = UIImage(data: data) {
                    inlineImageCache[inlineImageKey(bookID: id, fileName: image.assetFileName)] = rendered
                }
            }

            books.insert(BookRecord(
                id: id,
                title: parsed.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? externalURL.deletingPathExtension().lastPathComponent : parsed.title,
                author: parsed.author,
                format: format,
                importedAt: Date(),
                lastReadAt: nil,
                totalWords: document.tokens.count,
                sourcePageCount: parsed.pageCount,
                currentWordIndex: 0,
                textFileName: textFileName,
                sourceFileName: externalURL.lastPathComponent
            ), at: 0)
            try await saveStateNow()
        } catch {
            await persistence.rollbackImport(bookID: id, textFileName: textFileName)
            books.removeAll { $0.id == id }
            coverImages.removeValue(forKey: id)
            inlineImageCache = inlineImageCache.filter { !$0.key.hasPrefix("\(id.uuidString)/") }
            try? await persistence.saveState(books: books, activity: activity)
            throw error
        }
    }

    func recordProgress(
        bookID: UUID,
        currentWordIndex: Int,
        sessionID: UUID,
        sessionStartedAt: Date,
        mode: ReadingMode,
        wordsTraversedDelta: Int,
        readingSecondsDelta: Double
    ) {
        guard let bookIndex = books.firstIndex(where: { $0.id == bookID }) else { return }
        let now = Date()
        books[bookIndex].currentWordIndex = min(max(0, currentWordIndex), max(books[bookIndex].totalWords - 1, 0))
        books[bookIndex].lastReadAt = now
        if books[bookIndex].currentWordIndex >= books[bookIndex].totalWords - 1 {
            books[bookIndex].status = .finished
            books[bookIndex].completedAt = books[bookIndex].completedAt ?? now
        } else if books[bookIndex].status != .finished {
            books[bookIndex].status = .reading
        }

        let words = max(0, wordsTraversedDelta)
        let seconds = max(0, readingSecondsDelta)
        if words > 0 || seconds > 0 {
            if let sessionIndex = activity.sessions.firstIndex(where: { $0.id == sessionID }) {
                activity.sessions[sessionIndex].wordsRead += words
                activity.sessions[sessionIndex].readingSeconds += seconds
                activity.sessions[sessionIndex].endedAt = now
                activity.sessions[sessionIndex].mode = mode
            } else {
                activity.sessions.append(ReadingSession(
                    id: sessionID,
                    bookID: bookID,
                    startedAt: sessionStartedAt,
                    endedAt: now,
                    wordsRead: words,
                    readingSeconds: seconds,
                    mode: mode
                ))
            }
        }
        queueStateSave()
    }

    func setPosition(bookID: UUID, currentWordIndex: Int) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].currentWordIndex = min(max(0, currentWordIndex), max(books[index].totalWords - 1, 0))
        books[index].lastReadAt = Date()
        if books[index].status == .wantToRead { books[index].status = .reading }
        queueStateSave()
    }

    func delete(_ book: BookRecord) {
        books.removeAll { $0.id == book.id }
        coverImages.removeValue(forKey: book.id)
        inlineImageCache = inlineImageCache.filter { !$0.key.hasPrefix("\(book.id.uuidString)/") }
        activity.annotations.removeAll { $0.bookID == book.id }
        activity.sessions.removeAll { $0.bookID == book.id }
        activity.comprehensionChecks.removeAll { $0.bookID == book.id }

        pendingDeletions.append(book)
        queueStateSave()
    }

    private func load() async {
        let snapshot = await persistence.load()
        books = snapshot.books
        activity = snapshot.activity
        coverImages = snapshot.covers.compactMapValues { UIImage(data: $0) }
        inlineImageCache = snapshot.inlineImages.compactMapValues { UIImage(data: $0) }
        isLoading = false
        loadWaiters.forEach { $0.resume() }
        loadWaiters.removeAll()
    }

    private func queueStateSave() {
        stateSaveRequested = true
        guard persistenceTask == nil else { return }
        persistenceTask = Task { await self.drainPersistenceQueue() }
    }

    private func drainPersistenceQueue() async {
        while stateSaveRequested || !pendingDeletions.isEmpty {
            stateSaveRequested = false
            let deletions = pendingDeletions
            pendingDeletions.removeAll()
            let books = books
            let activity = activity
            for book in deletions { await persistence.delete(book) }
            do {
                try await persistence.saveState(books: books, activity: activity)
            } catch {
                print("TempoRead persistence save failed: \(error)")
            }
        }
        persistenceTask = nil
    }

    private func saveStateNow() async throws {
        await persistenceTask?.value
        try await persistence.saveState(books: books, activity: activity)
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
