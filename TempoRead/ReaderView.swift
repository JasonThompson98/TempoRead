import SwiftUI
import Combine

struct ReaderView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("readerWPM") private var storedWPM = 300
    @AppStorage("readingMode") private var storedMode = ReadingMode.rsvp.rawValue
    @AppStorage("rsvpFontSize") private var rsvpFontSize = 58.0
    @AppStorage("guidedFontSize") private var guidedFontSize = 24.0

    let bookID: UUID
    @StateObject private var holder = EngineHolder()
    @State private var showSpeed = false
    @State private var showInfo = false
    @State private var loadError: String?

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if let engine = holder.engine, let book = store.book(id: bookID) {
                reader(engine: engine, book: book)
            } else if let loadError {
                ContentUnavailableView("Reader unavailable", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .task { loadEngine() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { holder.engine?.pause() }
        }
        .onDisappear { holder.engine?.finishSession() }
    }

    @ViewBuilder
    private func reader(engine: ReaderEngine, book: BookRecord) -> some View {
        VStack(spacing: 0) {
            topBar(engine: engine, book: book)
            Group {
                if engine.mode == .rsvp {
                    RSVPReaderPane(engine: engine, fontSize: rsvpFontSize)
                } else {
                    GuidedReaderPane(engine: engine, fontSize: guidedFontSize)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            bottomControls(engine: engine, book: book)
        }
        .environmentObject(engine)
        .sheet(isPresented: $showSpeed) { speedSheet(engine: engine) }
        .sheet(isPresented: $showInfo) { bookInfo(book: book, engine: engine) }
    }

    private func topBar(engine: ReaderEngine, book: BookRecord) -> some View {
        HStack(spacing: 12) {
            Button {
                engine.finishSession()
                storedWPM = engine.wpm
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 36, height: 36)
                    .background(.thinMaterial, in: Circle())
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).font(.headline).lineLimit(1)
                Text("\(book.progressPercent)% • \(engine.estimatedMinutesRemaining) min left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { showInfo = true } label: {
                Image(systemName: "info.circle")
                    .frame(width: 36, height: 36)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func bottomControls(engine: ReaderEngine, book: BookRecord) -> some View {
        VStack(spacing: 13) {
            HStack(spacing: 12) {
                Text("\(book.progressPercent)%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { engine.progress },
                    set: { engine.seek(to: $0) }
                ), in: 0...1)
                Text("100%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Picker("Mode", selection: $holder.modeBinding) {
                ForEach(ReadingMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
            }
            .pickerStyle(.segmented)
            .onChange(of: holder.modeBinding) { _, mode in storedMode = mode.rawValue }

            HStack(spacing: 18) {
                Button { engine.jump(by: -25) } label: {
                    Image(systemName: "gobackward")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Back 25 words")

                Button { engine.togglePlayback() } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 27, weight: .bold))
                        .frame(width: 66, height: 66)
                        .background(.tint, in: Circle())
                        .foregroundStyle(Color(uiColor: .systemBackground))
                }

                Button { engine.jump(by: 25) } label: {
                    Image(systemName: "goforward")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Forward 25 words")
            }

            HStack(spacing: 8) {
                Button { changeWPM(engine, by: -10) } label: {
                    Image(systemName: "minus")
                        .frame(width: 38, height: 38)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Decrease speed by 10 words per minute")

                Button { showSpeed = true } label: {
                    HStack(spacing: 4) {
                        Text("\(engine.wpm)").font(.headline.monospacedDigit())
                        Text("WPM").font(.caption2)
                    }
                    .frame(width: 82, height: 38)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the precise speed and text size controls")

                Button { changeWPM(engine, by: 10) } label: {
                    Image(systemName: "plus")
                        .frame(width: 38, height: 38)
                        .background(.tint, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(Color(uiColor: .systemBackground))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Increase speed by 10 words per minute")

                Spacer(minLength: 6)

                Button { changeTextSize(for: engine.mode, by: -2) } label: {
                    Text("A").font(.caption)
                        .frame(width: 38, height: 38)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Decrease text size")

                Button { changeTextSize(for: engine.mode, by: 2) } label: {
                    Text("A").font(.title3)
                        .frame(width: 38, height: 38)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Increase text size")
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
    }

    private func changeWPM(_ engine: ReaderEngine, by delta: Int) {
        engine.changeWPM(engine.wpm + delta)
        storedWPM = engine.wpm
    }

    private func changeTextSize(for mode: ReadingMode, by delta: Double) {
        if mode == .rsvp {
            rsvpFontSize = min(max(rsvpFontSize + delta, 36), 84)
        } else {
            guidedFontSize = min(max(guidedFontSize + delta, 18), 38)
        }
    }

    private func speedSheet(engine: ReaderEngine) -> some View {
        NavigationStack {
            VStack(spacing: 24) {
                VStack(spacing: 4) {
                    Text("\(engine.wpm)")
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("words per minute").foregroundStyle(.secondary)
                }

                Slider(value: Binding(
                    get: { Double(engine.wpm) },
                    set: { engine.changeWPM(Int($0)); storedWPM = engine.wpm }
                ), in: 10...2000, step: 10)

                HStack {
                    Button { engine.changeWPM(engine.wpm - 10); storedWPM = engine.wpm } label: {
                        Label("10", systemImage: "minus")
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button { engine.changeWPM(engine.wpm + 10); storedWPM = engine.wpm } label: {
                        Label("10", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Text size").font(.headline)
                    Slider(value: Binding(
                        get: { engine.mode == .rsvp ? rsvpFontSize : guidedFontSize },
                        set: { if engine.mode == .rsvp { rsvpFontSize = $0 } else { guidedFontSize = $0 } }
                    ), in: engine.mode == .rsvp ? 36...84 : 18...38, step: 1)
                }

                Spacer()
            }
            .padding(24)
            .navigationTitle("Reading pace")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showSpeed = false } } }
        }
        .presentationDetents([.medium])
    }

    private func bookInfo(book: BookRecord, engine: ReaderEngine) -> some View {
        NavigationStack {
            List {
                Section("Progress") {
                    LabeledContent("Through book", value: "\(book.progressPercent)%")
                    LabeledContent("Words read", value: book.totalWordsTraversed.formatted())
                    LabeledContent("Current word", value: "\(engine.currentIndex.formatted()) of \(book.totalWords.formatted())")
                    LabeledContent("Pages read", value: String(format: "%.1f of %d", book.pagesRead, book.pageCount))
                }
                Section("Reading metrics") {
                    LabeledContent("Average WPM", value: "\(book.averageWPM)")
                    LabeledContent("Time spent", value: book.readingSeconds.shortDuration)
                    LabeledContent("Estimated time left", value: "\(engine.estimatedMinutesRemaining) min")
                }
                Section("File") {
                    LabeledContent("Format", value: book.format.label)
                    LabeledContent("Source", value: book.sourceFileName)
                }
            }
            .navigationTitle("Book details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showInfo = false } } }
        }
    }

    private func loadEngine() {
        guard holder.engine == nil, let book = store.book(id: bookID) else { return }
        do {
            let text = try store.text(for: book)
            let tokens = TextTools.readingTokens(from: text)
            holder.engine = ReaderEngine(book: book, tokens: tokens, store: store, wpm: storedWPM)
            holder.engine?.mode = ReadingMode(rawValue: storedMode) ?? .rsvp
        } catch {
            loadError = error.localizedDescription
        }
    }
}

@MainActor
private final class EngineHolder: ObservableObject {
    @Published var engine: ReaderEngine? {
        didSet {
            engineSubscription = engine?.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }
        }
    }
    private var engineSubscription: AnyCancellable?

    var modeBinding: ReadingMode {
        get { engine?.mode ?? .rsvp }
        set { engine?.mode = newValue }
    }
}

private struct RSVPReaderPane: View {
    @ObservedObject var engine: ReaderEngine
    let fontSize: Double

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 20) {
                Spacer()
                ZStack {
                    Rectangle()
                        .fill(.secondary.opacity(0.12))
                        .frame(width: 1, height: 22)
                        .offset(y: -52)
                    Rectangle()
                        .fill(.secondary.opacity(0.12))
                        .frame(width: 1, height: 22)
                        .offset(y: 52)
                    ORPWord(word: engine.currentWord, fontSize: fontSize)
                        .frame(maxWidth: geo.size.width - 36)
                }
                .frame(height: 180)
                Text("Tap anywhere to \(engine.isPlaying ? "pause" : "read")")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { engine.togglePlayback() }
        }
    }
}

private struct GuidedReaderPane: View {
    @ObservedObject var engine: ReaderEngine
    let fontSize: Double

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(engine.paragraphRanges.indices, id: \.self) { paragraph in
                        WordWrapLayout(horizontalSpacing: fontSize * 0.24, verticalSpacing: 8) {
                            ForEach(engine.paragraphRanges[paragraph], id: \.self) { index in
                                guidedWord(at: index)
                                    .id(index)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 40)
            }
            .onChange(of: engine.currentIndex) { _, newValue in
                proxy.scrollTo(newValue, anchor: .center)
            }
            .onAppear { proxy.scrollTo(engine.currentIndex, anchor: .center) }
            .contentShape(Rectangle())
            .onTapGesture { engine.togglePlayback() }
        }
    }

    private func guidedWord(at index: Int) -> some View {
        let token = engine.tokens[index]
        return Text(token.text)
            .font(.system(
                size: fontSize,
                weight: token.isEmphasized ? .semibold : .regular,
                design: .rounded
            ))
            .foregroundStyle(index == engine.currentIndex ? Color.primary : Color.secondary)
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(
                index == engine.currentIndex ? Color.accentColor.opacity(0.22) : Color.clear,
                in: RoundedRectangle(cornerRadius: 4)
            )
    }
}

private struct WordWrapLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        layout(subviews: subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let result = layout(subviews: subviews, width: bounds.width)
        for (index, point) in result.positions.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                anchor: .topLeading,
                proposal: .unspecified
            )
        }
    }

    private func layout(subviews: Subviews, width: CGFloat) -> (size: CGSize, positions: [CGPoint]) {
        var positions: [CGPoint] = []
        var cursor = CGPoint.zero
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if cursor.x > 0, cursor.x + size.width > width {
                cursor.x = 0
                cursor.y += lineHeight + verticalSpacing
                lineHeight = 0
            }
            positions.append(cursor)
            cursor.x += size.width + horizontalSpacing
            lineHeight = max(lineHeight, size.height)
            usedWidth = max(usedWidth, cursor.x - horizontalSpacing)
        }

        return (
            CGSize(width: min(usedWidth, width), height: cursor.y + lineHeight),
            positions
        )
    }
}
