import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var showImporter = false
    @State private var showStats = false
    @State private var selectedBook: BookRecord?
    @State private var bookPendingDeletion: BookRecord?
    @State private var searchText = ""
    @State private var sortOrder: LibrarySort = .recent
    @State private var shelf: LibraryShelf = .all
    @State private var selectedCollection: String?
    @State private var collectionBook: BookRecord?
    @State private var collectionName = ""
    @AppStorage("libraryLayout") private var libraryLayout = "list"

    private var allowedTypes: [UTType] {
        [UTType.pdf, UTType(filenameExtension: "epub") ?? .data, UTType(filenameExtension: "mobi") ?? .data]
    }

    private var visibleBooks: [BookRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let shelfBooks = store.books.filter { book in
            if let selectedCollection, book.collection != selectedCollection { return false }
            switch shelf {
            case .all: return true
            case .wantToRead: return book.status == .wantToRead
            case .reading: return book.status == .reading
            case .finished: return book.status == .finished
            }
        }
        let matches = query.isEmpty ? shelfBooks : shelfBooks.filter { book in
            book.title.localizedCaseInsensitiveContains(query)
                || (book.author?.localizedCaseInsensitiveContains(query) ?? false)
                || book.sourceFileName.localizedCaseInsensitiveContains(query)
        }

        return matches.sorted { lhs, rhs in
            switch sortOrder {
            case .recent:
                return (lhs.lastReadAt ?? lhs.importedAt) > (rhs.lastReadAt ?? rhs.importedAt)
            case .title:
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            case .progress:
                return lhs.progress == rhs.progress
                    ? lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                    : lhs.progress > rhs.progress
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 18) {
                    header
                    if store.isLoading {
                        ProgressView("Loading library…")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                    } else if store.books.isEmpty {
                        EmptyLibraryCard { showImporter = true }
                    } else {
                        aggregateStrip
                        shelfPicker
                        if let recent = store.books
                            .filter({ $0.status == .reading })
                            .sorted(by: { ($0.lastReadAt ?? .distantPast) > ($1.lastReadAt ?? .distantPast) })
                            .first {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Continue Reading").font(.title3.bold())
                                BookCard(book: recent) { selectedBook = recent }
                            }
                        }
                        if visibleBooks.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                                .padding(.top, 28)
                        } else {
                            if libraryLayout == "grid" {
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                                    ForEach(visibleBooks) { book in
                                        BookGridCard(book: book) { selectedBook = book }
                                            .contextMenu { bookMenu(book) }
                                    }
                                }
                            } else {
                                ForEach(visibleBooks) { book in
                                    BookCard(book: book) { selectedBook = book }
                                        .contextMenu { bookMenu(book) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showStats = true } label: { Image(systemName: "chart.bar.xaxis") }
                    Menu {
                        Picker("Sort library", selection: $sortOrder) {
                            ForEach(LibrarySort.allCases) { option in
                                Label(option.title, systemImage: option.systemImage).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    Button { libraryLayout = libraryLayout == "grid" ? "list" : "grid" } label: {
                        Image(systemName: libraryLayout == "grid" ? "list.bullet" : "square.grid.2x2")
                    }
                    Button { showImporter = true } label: { Image(systemName: "plus") }
                }
            }
            .searchable(text: $searchText, prompt: "Search books and authors")
            .fileImporter(isPresented: $showImporter, allowedContentTypes: allowedTypes, allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task { await store.importDocument(from: url) }
                }
            }
            .sheet(isPresented: $showStats) { StatsView() }
            .sheet(item: $collectionBook) { book in
                CollectionEditor(book: book, collectionName: $collectionName)
            }
            .fullScreenCover(item: $selectedBook) { book in
                ReaderView(bookID: book.id)
            }
            .alert("Couldn’t import book", isPresented: Binding(
                get: { store.importError != nil },
                set: { if !$0 { store.importError = nil } }
            )) {
                Button("OK", role: .cancel) { store.importError = nil }
            } message: {
                Text(store.importError ?? "Unknown import error")
            }
            .alert("Delete book?", isPresented: Binding(
                get: { bookPendingDeletion != nil },
                set: { if !$0 { bookPendingDeletion = nil } }
            ), presenting: bookPendingDeletion) { book in
                Button("Cancel", role: .cancel) { bookPendingDeletion = nil }
                Button("Delete", role: .destructive) {
                    store.delete(book)
                    bookPendingDeletion = nil
                }
            } message: { book in
                Text("“\(book.title)” and its saved reading progress will be removed from this device.")
            }
            .overlay {
                if store.isImporting {
                    ZStack {
                        Color.black.opacity(0.12).ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView().controlSize(.large)
                            Text(store.importStatus ?? "Preparing your book…").font(.headline)
                        }
                        .padding(24)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("TempoRead")
                .font(.system(size: 36, weight: .bold, design: .rounded))
            Text("Read at the pace your attention can handle.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private var aggregateStrip: some View {
        let metrics = store.aggregateMetrics
        return HStack(spacing: 10) {
            MetricCard(title: "Avg WPM", value: "\(metrics.averageWPM)", systemImage: "gauge.with.dots.needle.67percent")
            MetricCard(title: "Words read", value: metrics.totalWords.formatted(), systemImage: "text.word.spacing")
        }
    }

    private var shelfPicker: some View {
        VStack(spacing: 10) {
            Picker("Shelf", selection: $shelf) {
                ForEach(LibraryShelf.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if !store.collections.isEmpty {
                Menu {
                    Button("All Collections") { selectedCollection = nil }
                    ForEach(store.collections, id: \.self) { collection in
                        Button(collection) { selectedCollection = collection }
                    }
                } label: {
                    Label(selectedCollection ?? "All Collections", systemImage: "rectangle.stack")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private func bookMenu(_ book: BookRecord) -> some View {
        Menu("Status") {
            ForEach(BookStatus.allCases) { status in
                Button { store.setStatus(status, for: book.id) } label: {
                    Label(status.rawValue, systemImage: book.status == status ? "checkmark" : "circle")
                }
            }
        }
        Menu("Collection") {
            ForEach(store.collections, id: \.self) { collection in
                Button(collection) { store.setCollection(collection, for: book.id) }
            }
            Button("New Collection…") {
                collectionName = book.collection ?? ""
                collectionBook = book
            }
            if book.collection != nil {
                Button("Remove from Collection", role: .destructive) { store.setCollection(nil, for: book.id) }
            }
        }
        Button(role: .destructive) { bookPendingDeletion = book } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

private enum LibraryShelf: String, CaseIterable, Identifiable {
    case all = "All"
    case wantToRead = "Want"
    case reading = "Reading"
    case finished = "Finished"
    var id: String { rawValue }
}

private enum LibrarySort: String, CaseIterable, Identifiable {
    case recent
    case title
    case progress

    var id: String { rawValue }
    var title: String {
        switch self {
        case .recent: return "Recently read"
        case .title: return "Title"
        case .progress: return "Progress"
        }
    }
    var systemImage: String {
        switch self {
        case .recent: return "clock"
        case .title: return "textformat"
        case .progress: return "chart.line.uptrend.xyaxis"
        }
    }
}

private struct CollectionEditor: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let book: BookRecord
    @Binding var collectionName: String

    var body: some View {
        NavigationStack {
            Form {
                TextField("Collection name", text: $collectionName)
                if !store.collections.isEmpty {
                    Section("Existing collections") {
                        ForEach(store.collections, id: \.self) { collection in
                            Button(collection) {
                                store.setCollection(collection, for: book.id)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add to Collection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.setCollection(collectionName, for: book.id)
                        dismiss()
                    }
                    .disabled(collectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .onDisappear { collectionName = "" }
    }
}

private struct BookCard: View {
    @EnvironmentObject private var store: LibraryStore
    let book: BookRecord
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.tint.opacity(0.12))
                    if let cover = store.coverImage(for: book) {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.tint)
                    }
                }
                .frame(width: 68, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(book.title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Text(book.author?.isEmpty == false ? book.author! : book.format.label)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    ProgressView(value: book.progress)
                        .tint(.accentColor)

                    HStack {
                        Text("\(book.progressPercent)%")
                        Spacer()
                        Text(book.positionLabel)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                ProgressRing(progress: book.progress, size: 52)
            }
            .padding(15)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var icon: String {
        switch book.format {
        case .epub: return "books.vertical.fill"
        case .mobi: return "book.pages.fill"
        case .pdf: return "doc.richtext.fill"
        }
    }
}

private struct BookGridCard: View {
    @EnvironmentObject private var store: LibraryStore
    let book: BookRecord
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(.tint.opacity(0.12))
                    if let cover = store.coverImage(for: book) {
                        Image(uiImage: cover).resizable().scaledToFill()
                    } else {
                        Image(systemName: "book.closed.fill").font(.system(size: 38)).foregroundStyle(.tint)
                    }
                }
                .aspectRatio(0.68, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14))

                Text(book.title).font(.headline).foregroundStyle(.primary).lineLimit(2)
                Text(book.author?.isEmpty == false ? book.author! : book.status.rawValue)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                ProgressView(value: book.progress)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}
