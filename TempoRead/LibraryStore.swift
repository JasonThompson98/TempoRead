import Foundation

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var books: [BookRecord] = []
    @Published var isImporting = false
    @Published var importStatus: String?
    @Published var importError: String?

    private let fileManager = FileManager.default

    init() {
        load()
    }

    var aggregateMetrics: AggregateMetrics {
        AggregateMetrics(
            totalWords: books.reduce(0) { $0 + $1.totalWordsTraversed },
            totalSeconds: books.reduce(0) { $0 + $1.readingSeconds },
            pagesRead: books.reduce(0) { $0 + $1.pagesRead },
            booksStarted: books.filter { $0.lastReadAt != nil }.count
        )
    }

    func book(id: UUID) -> BookRecord? { books.first { $0.id == id } }

    func text(for book: BookRecord) throws -> String {
        try String(contentsOf: textsDirectory.appendingPathComponent(book.textFileName), encoding: .utf8)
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
            let words = TextTools.words(from: normalized)
            guard !words.isEmpty else { throw ReaderError.emptyDocument }

            try normalized.write(to: textURL, atomically: true, encoding: .utf8)

            let book = BookRecord(
                id: id,
                title: parsed.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? externalURL.deletingPathExtension().lastPathComponent
                    : parsed.title,
                author: parsed.author,
                format: format,
                importedAt: Date(),
                lastReadAt: nil,
                totalWords: words.count,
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
            throw error
        }
    }

    func updateProgress(bookID: UUID, currentWordIndex: Int, wordsTraversedDelta: Int, readingSecondsDelta: Double) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].currentWordIndex = min(max(0, currentWordIndex), max(books[index].totalWords - 1, 0))
        books[index].totalWordsTraversed += max(0, wordsTraversedDelta)
        books[index].readingSeconds += max(0, readingSecondsDelta)
        books[index].lastReadAt = Date()
        save()
    }

    func setPosition(bookID: UUID, currentWordIndex: Int) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].currentWordIndex = min(max(0, currentWordIndex), max(books[index].totalWords - 1, 0))
        books[index].lastReadAt = Date()
        save()
    }

    func delete(_ book: BookRecord) {
        books.removeAll { $0.id == book.id }
        try? fileManager.removeItem(at: textsDirectory.appendingPathComponent(book.textFileName))
        let sourceBase = sourcesDirectory.appendingPathComponent(book.id.uuidString)
        if let files = try? fileManager.contentsOfDirectory(at: sourcesDirectory, includingPropertiesForKeys: nil) {
            for url in files where url.deletingPathExtension().lastPathComponent == sourceBase.lastPathComponent {
                try? fileManager.removeItem(at: url)
            }
        }
        save()
    }

    private var rootDirectory: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("TempoRead", isDirectory: true)
    }
    private var textsDirectory: URL { rootDirectory.appendingPathComponent("Texts", isDirectory: true) }
    private var sourcesDirectory: URL { rootDirectory.appendingPathComponent("Sources", isDirectory: true) }
    private var metadataURL: URL { rootDirectory.appendingPathComponent("library.json") }

    private func ensureDirectories() throws {
        try fileManager.createDirectory(at: textsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: sourcesDirectory, withIntermediateDirectories: true)
    }

    private func load() {
        do {
            try ensureDirectories()
            let data = try Data(contentsOf: metadataURL)
            books = try JSONDecoder().decode([BookRecord].self, from: data)
        } catch {
            books = []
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

    static func format(for url: URL) throws -> BookFormat {
        switch url.pathExtension.lowercased() {
        case "epub": return .epub
        case "mobi": return .mobi
        case "pdf": return .pdf
        default: throw ReaderError.unsupportedFormat
        }
    }
}
