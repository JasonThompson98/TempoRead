import Foundation

struct LibraryPersistenceSnapshot {
    var books: [BookRecord]
    var activity: ReaderActivity
    var covers: [UUID: Data]
    var inlineImages: [String: Data]
}

/// Owns the complete on-disk representation of the library. Callers provide
/// value snapshots; all filesystem and Codable work stays off the main actor.
actor LibraryPersistence {
    private let fileManager: FileManager
    private let rootDirectoryURL: URL

    init(fileManager: FileManager = .default, rootDirectory: URL? = nil) {
        self.fileManager = fileManager
        self.rootDirectoryURL = rootDirectory ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TempoRead", isDirectory: true)
    }

    func load() -> LibraryPersistenceSnapshot {
        do {
            try ensureDirectories()
        } catch {
            return LibraryPersistenceSnapshot(books: [], activity: ReaderActivity(), covers: [:], inlineImages: [:])
        }

        var books = (try? decode([BookRecord].self, from: metadataURL)) ?? []
        var activity = (try? decode(ReaderActivity.self, from: activityURL)) ?? ReaderActivity()
        let migrated = migrateLegacyMetrics(books: &books, activity: &activity)

        var covers: [UUID: Data] = [:]
        var inlineImages: [String: Data] = [:]
        for book in books {
            let coverURL = coversDirectory.appendingPathComponent("\(book.id.uuidString).cover")
            if let data = try? Data(contentsOf: coverURL) { covers[book.id] = data }

            let documentURL = documentsDirectory.appendingPathComponent("\(book.id.uuidString).json")
            guard let document = try? decode(BookDocument.self, from: documentURL) else { continue }
            for image in document.inlineImages {
                let key = inlineImageKey(bookID: book.id, fileName: image.assetFileName)
                let assetURL = inlineAssetsDirectory
                    .appendingPathComponent(book.id.uuidString, isDirectory: true)
                    .appendingPathComponent(image.assetFileName)
                if let data = try? Data(contentsOf: assetURL) { inlineImages[key] = data }
            }
        }

        if migrated { try? saveState(books: books, activity: activity) }
        return LibraryPersistenceSnapshot(books: books, activity: activity, covers: covers, inlineImages: inlineImages)
    }

    func document(for book: BookRecord) throws -> BookDocument {
        let url = documentsDirectory.appendingPathComponent("\(book.id.uuidString).json")
        if let document = try? decode(BookDocument.self, from: url) { return document }

        let textURL = textsDirectory.appendingPathComponent(book.textFileName)
        let text = try String(contentsOf: textURL, encoding: .utf8)
        let document = BookDocument.build(text: text)
        try saveDocument(document, bookID: book.id)
        return document
    }

    func copySource(from externalURL: URL, bookID: UUID, pathExtension: String) throws -> URL {
        try ensureDirectories()
        let destination = sourcesDirectory
            .appendingPathComponent(bookID.uuidString)
            .appendingPathExtension(pathExtension.lowercased())
        if fileManager.fileExists(atPath: destination.path) { try fileManager.removeItem(at: destination) }
        do {
            try fileManager.copyItem(at: externalURL, to: destination)
            return destination
        } catch {
            throw ReaderError.fileAccess
        }
    }

    func commitImport(
        bookID: UUID,
        normalizedText: String,
        textFileName: String,
        document: BookDocument,
        coverData: Data?,
        inlineAssets: [String: Data]
    ) throws {
        try ensureDirectories()
        try normalizedText.write(
            to: textsDirectory.appendingPathComponent(textFileName),
            atomically: true,
            encoding: .utf8
        )
        try saveDocument(document, bookID: bookID)
        if let coverData {
            try coverData.write(
                to: coversDirectory.appendingPathComponent("\(bookID.uuidString).cover"),
                options: .atomic
            )
        }
        let assetDirectory = inlineAssetsDirectory.appendingPathComponent(bookID.uuidString, isDirectory: true)
        try fileManager.createDirectory(at: assetDirectory, withIntermediateDirectories: true)
        for (fileName, data) in inlineAssets {
            try data.write(to: assetDirectory.appendingPathComponent(fileName), options: .atomic)
        }
    }

    func saveState(books: [BookRecord], activity: ReaderActivity) throws {
        try ensureDirectories()
        try encode(books, to: metadataURL)
        try encode(activity, to: activityURL)
    }

    func delete(_ book: BookRecord) {
        try? fileManager.removeItem(at: textsDirectory.appendingPathComponent(book.textFileName))
        try? fileManager.removeItem(at: documentsDirectory.appendingPathComponent("\(book.id.uuidString).json"))
        try? fileManager.removeItem(at: coversDirectory.appendingPathComponent("\(book.id.uuidString).cover"))
        try? fileManager.removeItem(at: inlineAssetsDirectory.appendingPathComponent(book.id.uuidString, isDirectory: true))
        if let files = try? fileManager.contentsOfDirectory(at: sourcesDirectory, includingPropertiesForKeys: nil) {
            for url in files where url.deletingPathExtension().lastPathComponent == book.id.uuidString {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    func rollbackImport(bookID: UUID, textFileName: String) {
        try? fileManager.removeItem(at: textsDirectory.appendingPathComponent(textFileName))
        try? fileManager.removeItem(at: documentsDirectory.appendingPathComponent("\(bookID.uuidString).json"))
        try? fileManager.removeItem(at: coversDirectory.appendingPathComponent("\(bookID.uuidString).cover"))
        try? fileManager.removeItem(at: inlineAssetsDirectory.appendingPathComponent(bookID.uuidString, isDirectory: true))
        if let files = try? fileManager.contentsOfDirectory(at: sourcesDirectory, includingPropertiesForKeys: nil) {
            for url in files where url.deletingPathExtension().lastPathComponent == bookID.uuidString {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    private var rootDirectory: URL { rootDirectoryURL }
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

    private func saveDocument(_ document: BookDocument, bookID: UUID) throws {
        try encode(document, to: documentsDirectory.appendingPathComponent("\(bookID.uuidString).json"), pretty: false)
    }

    private func encode<T: Encodable>(_ value: T, to url: URL, pretty: Bool = true) throws {
        let encoder = JSONEncoder()
        if pretty { encoder.outputFormatting = [.prettyPrinted, .sortedKeys] }
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    private func decode<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    private func migrateLegacyMetrics(books: inout [BookRecord], activity: inout ReaderActivity) -> Bool {
        var changed = false
        for index in books.indices {
            let bookID = books[index].id
            let existing = activity.sessions.lazy.filter { $0.bookID == bookID }
            let recordedWords = existing.reduce(0) { $0 + $1.wordsRead }
            let recordedSeconds = existing.reduce(0) { $0 + $1.readingSeconds }
            let missingWords = max(0, books[index].legacyWordsRead - recordedWords)
            let missingSeconds = max(0, books[index].legacyReadingSeconds - recordedSeconds)
            if missingWords > 0 || missingSeconds > 0 {
                let endedAt = books[index].lastReadAt ?? books[index].importedAt
                activity.sessions.append(ReadingSession(
                    id: UUID(),
                    bookID: bookID,
                    startedAt: endedAt.addingTimeInterval(-missingSeconds),
                    endedAt: endedAt,
                    wordsRead: missingWords,
                    readingSeconds: missingSeconds,
                    mode: .book
                ))
                changed = true
            }
            if books[index].legacyWordsRead != 0 || books[index].legacyReadingSeconds != 0 {
                books[index].legacyWordsRead = 0
                books[index].legacyReadingSeconds = 0
                changed = true
            }
        }
        return changed
    }

    private func inlineImageKey(bookID: UUID, fileName: String) -> String {
        "\(bookID.uuidString)/\(fileName)"
    }
}
