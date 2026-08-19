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

    private var allowedTypes: [UTType] {
        [UTType.pdf, UTType(filenameExtension: "epub") ?? .data, UTType(filenameExtension: "mobi") ?? .data]
    }

    private var visibleBooks: [BookRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = query.isEmpty ? store.books : store.books.filter { book in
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
                    if store.books.isEmpty {
                        EmptyLibraryCard { showImporter = true }
                    } else {
                        aggregateStrip
                        if visibleBooks.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                                .padding(.top, 28)
                        } else {
                            ForEach(visibleBooks) { book in
                                BookCard(book: book) { selectedBook = book }
                                    .contextMenu {
                                        Button(role: .destructive) { bookPendingDeletion = book } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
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

private struct BookCard: View {
    let book: BookRecord
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.tint.opacity(0.12))
                    Image(systemName: icon)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.tint)
                }
                .frame(width: 68, height: 88)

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
