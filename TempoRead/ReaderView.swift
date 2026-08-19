import SwiftUI
import Combine
import UIKit

struct ReaderView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("readerWPM") private var storedWPM = 300
    @AppStorage("readingMode") private var storedMode = ReadingMode.book.rawValue
    @AppStorage("rsvpFontSize") private var rsvpFontSize = 58.0
    @AppStorage("guidedFontSize") private var guidedFontSize = 24.0
    @AppStorage("readerTheme") private var themeName = ReaderTheme.system.rawValue
    @AppStorage("readerFont") private var fontName = ReaderFont.fast.rawValue
    @AppStorage("readerMargin") private var readerMargin = 20.0
    @AppStorage("readerLineSpacing") private var readerLineSpacing = 8.0
    @AppStorage("readerCharacterSpacing") private var readerCharacterSpacing = 0.0
    @AppStorage("readerWordSpacing") private var readerWordSpacing = 2.0
    @AppStorage("readerJustified") private var readerJustified = false
    @AppStorage("readerBoldText") private var readerBoldText = false
    @AppStorage("readerFastPrefix") private var readerFastPrefix = false
    @AppStorage("bookFlow") private var bookFlow = "scroll"
    @AppStorage("readerBrightness") private var readerBrightness = 1.0
    @AppStorage("guideDimAmount") private var guideDimAmount = 0.55
    @AppStorage("guideHighlightStyle") private var guideHighlightStyleName = GuideHighlightStyle.spotlight.rawValue
    @AppStorage("readerOrientationLock") private var orientationLockName = ReaderOrientationLock.system.rawValue
    @AppStorage("adaptivePacing") private var adaptivePacing = true
    @AppStorage("pacingPreset") private var pacingPresetName = PacingPreset.recommended.rawValue
    @AppStorage("sentencePauseMultiplier") private var sentencePauseMultiplier = ReaderPacing.recommended.sentenceMultiplier
    @AppStorage("clausePauseMultiplier") private var clausePauseMultiplier = ReaderPacing.recommended.clauseMultiplier
    @AppStorage("commaPauseMultiplier") private var commaPauseMultiplier = ReaderPacing.recommended.commaMultiplier
    @AppStorage("longWordPauseMultiplier") private var longWordPauseMultiplier = ReaderPacing.recommended.longWordMultiplier
    @AppStorage("imagePauseSeconds") private var imagePauseSeconds = ReaderPacing.recommended.imagePauseSeconds
    @AppStorage("speedRamping") private var speedRamping = false
    @AppStorage("comprehensionCheckpoints") private var comprehensionCheckpoints = false
    @AppStorage("phraseSize") private var phraseSize = 3

    let bookID: UUID
    @StateObject private var holder = EngineHolder()
    @State private var showSpeed = false
    @State private var showInfo = false
    @State private var showNavigation = false
    @State private var showAppearance = false
    @State private var annotationIndex: Int?
    @State private var loadError: String?

    private var theme: ReaderTheme { ReaderTheme(rawValue: themeName) ?? .system }
    private var readerFont: ReaderFont { ReaderFont(rawValue: fontName) ?? .fast }
    private var guideHighlightStyle: GuideHighlightStyle {
        GuideHighlightStyle(rawValue: guideHighlightStyleName) ?? .spotlight
    }
    private var orientationLock: ReaderOrientationLock {
        ReaderOrientationLock(rawValue: orientationLockName) ?? .system
    }
    private var currentPacing: ReaderPacing {
        ReaderPacing(
            enabled: adaptivePacing,
            sentenceMultiplier: sentencePauseMultiplier,
            clauseMultiplier: clausePauseMultiplier,
            commaMultiplier: commaPauseMultiplier,
            longWordMultiplier: longWordPauseMultiplier,
            imagePauseSeconds: imagePauseSeconds
        )
    }

    var body: some View {
        ZStack {
            theme.backgroundColor.ignoresSafeArea()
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
        .onAppear { applyOrientationLock(orientationLock) }
        .onChange(of: orientationLockName) { _, _ in applyOrientationLock(orientationLock) }
        .onDisappear {
            holder.engine?.finishSession()
            applyOrientationLock(.system)
        }
        .preferredColorScheme(theme.preferredColorScheme)
        .overlay {
            Color.black.opacity(max(0, 1 - readerBrightness) * 0.65)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func reader(engine: ReaderEngine, book: BookRecord) -> some View {
        VStack(spacing: 0) {
            topBar(engine: engine, book: book)
            Group {
                if engine.mode == .book {
                    BookReaderPane(
                        engine: engine,
                        fontSize: guidedFontSize,
                        font: readerFont,
                        boldText: readerBoldText,
                        margin: readerMargin,
                        lineSpacing: readerLineSpacing,
                        characterSpacing: readerCharacterSpacing,
                        wordSpacing: readerWordSpacing,
                        justified: readerJustified,
                        fastPrefix: readerFastPrefix,
                        flow: bookFlow,
                        foreground: theme.foregroundColor,
                        annotationIndex: $annotationIndex
                    )
                } else if engine.mode == .rsvp {
                    RSVPReaderPane(
                        engine: engine,
                        fontSize: rsvpFontSize,
                        font: readerFont,
                        characterSpacing: readerCharacterSpacing,
                        fastPrefix: readerFastPrefix
                    )
                } else if engine.mode == .phrase {
                    PhraseReaderPane(
                        engine: engine,
                        fontSize: rsvpFontSize,
                        font: readerFont,
                        characterSpacing: readerCharacterSpacing,
                        fastPrefix: readerFastPrefix
                    )
                } else {
                    GuidedReaderPane(
                        engine: engine,
                        fontSize: guidedFontSize,
                        font: readerFont,
                        boldText: readerBoldText,
                        margin: readerMargin,
                        lineSpacing: readerLineSpacing,
                        characterSpacing: readerCharacterSpacing,
                        wordSpacing: readerWordSpacing,
                        justified: readerJustified,
                        fastPrefix: readerFastPrefix,
                        dimAmount: guideDimAmount,
                        highlightStyle: guideHighlightStyle
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if engine.showControls {
                bottomControls(engine: engine)
            }
        }
        .environmentObject(engine)
        .sheet(isPresented: $showSpeed) { speedSheet(engine: engine) }
        .sheet(isPresented: $showInfo) { bookInfo(book: book, engine: engine) }
        .sheet(isPresented: $showNavigation) { ReaderNavigationSheet(engine: engine) }
        .sheet(isPresented: $showAppearance) { appearanceSheet(engine: engine) }
        .sheet(isPresented: Binding(
            get: { annotationIndex != nil },
            set: { if !$0 { annotationIndex = nil } }
        )) {
            if let index = annotationIndex { AnnotationSheet(engine: engine, wordIndex: index) }
        }
        .sheet(item: Binding(
            get: { engine.pendingCheckpoint },
            set: { if $0 == nil { engine.pendingCheckpoint = nil } }
        )) { chapter in
            ComprehensionSheet(chapter: chapter) { rating in engine.submitCheckpoint(rating: rating) }
                .interactiveDismissDisabled()
        }
    }

    private func topBar(engine: ReaderEngine, book: BookRecord) -> some View {
        HStack(spacing: 12) {
            Button {
                closeReader(engine)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 36, height: 36)
                    .background(.thinMaterial, in: Circle())
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).font(.headline).lineLimit(1)
                Text(engine.currentChapter?.title ?? "\(book.progressPercent)% • \(engine.estimatedMinutesRemaining) min left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { engine.showControls.toggle() } label: {
                Image(systemName: engine.showControls ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                    .frame(width: 30, height: 36)
            }
            .accessibilityLabel(engine.showControls ? "Hide reading controls" : "Show reading controls")
            Button { engine.navigateBack() } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(width: 32, height: 36)
            }
            .disabled(!engine.canNavigateBack)
            Button { showNavigation = true } label: {
                Image(systemName: "list.bullet")
                    .frame(width: 32, height: 36)
            }
            Menu {
                Button { engine.navigateForward() } label: { Label("Return Forward", systemImage: "arrow.uturn.forward") }
                    .disabled(!engine.canNavigateForward)
                Button { addBookmark(engine: engine) } label: { Label("Add Bookmark", systemImage: "bookmark") }
                Button { showAppearance = true } label: { Label("Themes & Settings", systemImage: "textformat.size") }
                Button { showInfo = true } label: { Label("Book Details", systemImage: "info.circle") }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 32, height: 36)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func closeReader(_ engine: ReaderEngine) {
        engine.finishSession()
        storedWPM = engine.wpm
        dismiss()
    }

    private func bottomControls(engine: ReaderEngine) -> some View {
        VStack(spacing: 13) {
            HStack(spacing: 12) {
                Text("\(engine.chapterProgressPercent)%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { engine.chapterProgress },
                    set: { engine.seekWithinCurrentChapter(to: $0) }
                ), in: 0...1)
                Text("Chapter")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Picker("Mode", selection: $holder.modeBinding) {
                ForEach(ReadingMode.allCases) { mode in Text(mode.shortLabel).tag(mode) }
            }
            .pickerStyle(.segmented)
            .onChange(of: holder.modeBinding) { _, mode in storedMode = mode.rawValue }

            if engine.mode.isSpeedReading {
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
            } else {
                HStack {
                    Label(engine.currentChapter?.title ?? "Reading", systemImage: "book.pages")
                        .font(.subheadline)
                        .lineLimit(1)
                    Spacer()
                    Button { addBookmark(engine: engine) } label: { Image(systemName: "bookmark") }
                    Button { showAppearance = true } label: { Image(systemName: "textformat.size") }
                }
                .frame(minHeight: 40)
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
        if mode == .rsvp || mode == .phrase {
            rsvpFontSize = min(max(rsvpFontSize + delta, 24), 84)
        } else {
            guidedFontSize = min(max(guidedFontSize + delta, 10), 38)
        }
    }

    private func addBookmark(engine: ReaderEngine) {
        let range = engine.currentIndex...engine.currentIndex
        store.addAnnotation(
            bookID: engine.bookID,
            kind: .bookmark,
            range: range,
            excerpt: engine.excerpt(for: range)
        )
    }

    private func appearanceSheet(engine: ReaderEngine) -> some View {
        NavigationStack {
            Form {
                Section("Theme") {
                    Picker("Page theme", selection: $themeName) {
                        ForEach(ReaderTheme.allCases) { theme in Text(theme.rawValue).tag(theme.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    VStack(alignment: .leading) {
                        Label("Page brightness", systemImage: "sun.max")
                        Slider(value: $readerBrightness, in: 0.35...1)
                    }
                    Button("Reset theme & layout", systemImage: "arrow.counterclockwise") {
                        resetAppearance()
                    }
                }
                Section("Typography") {
                    Picker("Font", selection: $fontName) {
                        ForEach(ReaderFont.allCases) { font in Text(font.rawValue).tag(font.rawValue) }
                    }
                    Toggle("Bold text", isOn: $readerBoldText)
                    Toggle("Bold first 2 letters", isOn: $readerFastPrefix)
                    LabeledContent("Text size") {
                        HStack {
                            Button { changeTextSize(for: engine.mode, by: -1) } label: { Image(systemName: "minus") }
                            Text("\(Int(engine.mode == .rsvp || engine.mode == .phrase ? rsvpFontSize : guidedFontSize))")
                                .monospacedDigit()
                            Button { changeTextSize(for: engine.mode, by: 1) } label: { Image(systemName: "plus") }
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("Margins").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $readerMargin, in: 8...42, step: 1)
                    }
                    VStack(alignment: .leading) {
                        Text("Line spacing").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $readerLineSpacing, in: 2...18, step: 1)
                    }
                    VStack(alignment: .leading) {
                        LabeledContent("Character spacing", value: readerCharacterSpacing.formatted(.number.precision(.fractionLength(2))))
                            .font(.caption)
                        Slider(value: $readerCharacterSpacing, in: -0.5...3, step: 0.25)
                    }
                    VStack(alignment: .leading) {
                        LabeledContent("Word spacing", value: readerWordSpacing.formatted(.number.precision(.fractionLength(0))))
                            .font(.caption)
                        Slider(value: $readerWordSpacing, in: 0...12, step: 1)
                    }
                    Toggle("Justify text", isOn: $readerJustified)
                    Text("Fast Sans and optional two-letter bolding are tuned for quick word recognition.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Guide focus") {
                    Picker("Highlight style", selection: $guideHighlightStyleName) {
                        ForEach(GuideHighlightStyle.allCases) { style in Text(style.rawValue).tag(style.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    VStack(alignment: .leading) {
                        LabeledContent("Dim non-focused words", value: "\(Int(guideDimAmount * 100))%")
                            .font(.caption)
                        Slider(value: $guideDimAmount, in: 0...0.85, step: 0.05)
                    }
                }
                Section("Book navigation") {
                    Picker("Reading flow", selection: $bookFlow) {
                        Label("Scroll", systemImage: "scroll").tag("scroll")
                        Label("Pages", systemImage: "book.pages").tag("pages")
                    }
                    .pickerStyle(.segmented)
                    Picker("Orientation", selection: $orientationLockName) {
                        ForEach(ReaderOrientationLock.allCases) { option in Text(option.rawValue).tag(option.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Speed reading") {
                    Picker("Pacing", selection: $pacingPresetName) {
                        ForEach(PacingPreset.allCases) { preset in Text(preset.label).tag(preset.rawValue) }
                    }
                    .onChange(of: pacingPresetName) { _, value in
                        applyPacingPreset(PacingPreset(rawValue: value) ?? .recommended, engine: engine)
                    }
                    Toggle("Adaptive punctuation pacing", isOn: $adaptivePacing)
                        .onChange(of: adaptivePacing) { _, _ in syncPacing(engine) }
                    if adaptivePacing {
                        pacingSlider(
                            "Sentence ending",
                            value: Binding(
                                get: { sentencePauseMultiplier },
                                set: { sentencePauseMultiplier = $0; pacingPresetName = PacingPreset.custom.rawValue; syncPacing(engine) }
                            ),
                            range: 1...2.5,
                            suffix: "×"
                        )
                        pacingSlider(
                            "Colon / semicolon",
                            value: Binding(
                                get: { clausePauseMultiplier },
                                set: { clausePauseMultiplier = $0; pacingPresetName = PacingPreset.custom.rawValue; syncPacing(engine) }
                            ),
                            range: 1...2,
                            suffix: "×"
                        )
                        pacingSlider(
                            "Comma",
                            value: Binding(
                                get: { commaPauseMultiplier },
                                set: { commaPauseMultiplier = $0; pacingPresetName = PacingPreset.custom.rawValue; syncPacing(engine) }
                            ),
                            range: 1...1.75,
                            suffix: "×"
                        )
                        pacingSlider(
                            "Long word",
                            value: Binding(
                                get: { longWordPauseMultiplier },
                                set: { longWordPauseMultiplier = $0; pacingPresetName = PacingPreset.custom.rawValue; syncPacing(engine) }
                            ),
                            range: 1...1.5,
                            suffix: "×"
                        )
                        pacingSlider(
                            "Illustration pause",
                            value: Binding(
                                get: { imagePauseSeconds },
                                set: { imagePauseSeconds = $0; pacingPresetName = PacingPreset.custom.rawValue; syncPacing(engine) }
                            ),
                            range: 0...2,
                            suffix: "s"
                        )
                    }
                    Toggle("Ramp up speed gradually", isOn: $speedRamping)
                        .onChange(of: speedRamping) { _, value in engine.speedRamping = value }
                    Toggle("Chapter comprehension checks", isOn: $comprehensionCheckpoints)
                        .onChange(of: comprehensionCheckpoints) { _, value in engine.comprehensionCheckpoints = value }
                    Stepper("Phrase size: \(phraseSize) words", value: $phraseSize, in: 2...5)
                        .onChange(of: phraseSize) { _, value in engine.phraseSize = value }
                }
            }
            .navigationTitle("Themes & Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showAppearance = false } } }
        }
    }

    @ViewBuilder
    private func pacingSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        suffix: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title, value: "\(value.wrappedValue.formatted(.number.precision(.fractionLength(2))))\(suffix)")
                .font(.caption)
            Slider(value: value, in: range, step: 0.05)
        }
    }

    private func applyPacingPreset(_ preset: PacingPreset, engine: ReaderEngine) {
        guard let configuration = ReaderPacing.preset(preset) else { return }
        adaptivePacing = configuration.enabled
        sentencePauseMultiplier = configuration.sentenceMultiplier
        clausePauseMultiplier = configuration.clauseMultiplier
        commaPauseMultiplier = configuration.commaMultiplier
        longWordPauseMultiplier = configuration.longWordMultiplier
        imagePauseSeconds = configuration.imagePauseSeconds
        syncPacing(engine)
    }

    private func syncPacing(_ engine: ReaderEngine) {
        engine.pacing = currentPacing
    }

    private func resetAppearance() {
        themeName = ReaderTheme.system.rawValue
        fontName = ReaderFont.fast.rawValue
        rsvpFontSize = 58
        guidedFontSize = 24
        readerMargin = 20
        readerLineSpacing = 8
        readerCharacterSpacing = 0
        readerWordSpacing = 2
        readerJustified = false
        readerBoldText = false
        readerFastPrefix = false
        readerBrightness = 1
        bookFlow = "scroll"
        guideDimAmount = 0.55
        guideHighlightStyleName = GuideHighlightStyle.spotlight.rawValue
        orientationLockName = ReaderOrientationLock.system.rawValue
    }

    private func applyOrientationLock(_ lock: ReaderOrientationLock) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        let orientations: UIInterfaceOrientationMask
        switch lock {
        case .system:
            orientations = UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
        case .portrait: orientations = .portrait
        case .landscape: orientations = .landscape
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations))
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
                        get: { engine.mode == .rsvp || engine.mode == .phrase ? rsvpFontSize : guidedFontSize },
                        set: {
                            if engine.mode == .rsvp || engine.mode == .phrase { rsvpFontSize = $0 }
                            else { guidedFontSize = $0 }
                        }
                    ), in: engine.mode == .rsvp || engine.mode == .phrase ? 24...84 : 10...38, step: 1)
                }

                Spacer()
            }
            .padding(24)
            .navigationTitle("Reading pace")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showSpeed = false } } }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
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
            let document = try store.document(for: book)
            holder.engine = ReaderEngine(
                book: book,
                document: document,
                store: store,
                wpm: storedWPM,
                pacing: currentPacing,
                speedRamping: speedRamping,
                comprehensionCheckpoints: comprehensionCheckpoints,
                phraseSize: phraseSize
            )
            holder.engine?.mode = ReadingMode(rawValue: storedMode) ?? .book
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

private struct ReaderWordText: View {
    let token: ReadingToken
    let fontSize: Double
    let font: ReaderFont
    let boldText: Bool
    let fastPrefix: Bool
    let characterSpacing: Double

    var body: some View {
        Text(ReaderTextStyler.word(
            token,
            fontSize: fontSize,
            font: font,
            boldText: boldText,
            fastPrefix: fastPrefix
        ))
        .tracking(characterSpacing)
    }
}

private struct ReaderPhraseText: View {
    let tokens: [ReadingToken]
    let fontSize: Double
    let font: ReaderFont
    let characterSpacing: Double
    let fastPrefix: Bool

    var body: some View {
        Text(ReaderTextStyler.phrase(
            tokens,
            fontSize: fontSize,
            font: font,
            fastPrefix: fastPrefix
        ))
        .tracking(characterSpacing)
    }
}

private enum ReaderTextStyler {
    static func word(
        _ token: ReadingToken,
        fontSize: Double,
        font: ReaderFont,
        boldText: Bool,
        fastPrefix: Bool
    ) -> AttributedString {
        var result = AttributedString(token.text)
        let baseWeight: Font.Weight = boldText || token.isEmphasized ? .semibold : .regular
        var baseFont = font.swiftUIFont(size: fontSize, weight: baseWeight)
        if token.italicized { baseFont = baseFont.italic() }
        result.font = baseFont

        if fastPrefix, !result.characters.isEmpty {
            let count = min(2, result.characters.count)
            let end = result.characters.index(result.startIndex, offsetBy: count)
            var prefixFont = font.swiftUIFont(size: fontSize, weight: .bold)
            if token.italicized { prefixFont = prefixFont.italic() }
            result[result.startIndex..<end].font = prefixFont
        }
        return result
    }

    static func phrase(
        _ tokens: [ReadingToken],
        fontSize: Double,
        font: ReaderFont,
        fastPrefix: Bool
    ) -> AttributedString {
        var result = AttributedString()
        for (index, token) in tokens.enumerated() {
            if index > 0 { result.append(AttributedString(" ")) }
            result.append(word(
                token,
                fontSize: fontSize,
                font: font,
                boldText: true,
                fastPrefix: fastPrefix
            ))
        }
        return result
    }
}

private struct RSVPReaderPane: View {
    @ObservedObject var engine: ReaderEngine
    let fontSize: Double
    let font: ReaderFont
    let characterSpacing: Double
    let fastPrefix: Bool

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
                    ORPWord(
                        word: engine.currentWord,
                        font: font.swiftUIFont(size: fontSize, weight: .regular),
                        characterSpacing: characterSpacing,
                        fastPrefix: fastPrefix,
                        italic: engine.tokens.indices.contains(engine.currentIndex)
                            ? engine.tokens[engine.currentIndex].italicized
                            : false
                    )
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

private struct PhraseReaderPane: View {
    @ObservedObject var engine: ReaderEngine
    let fontSize: Double
    let font: ReaderFont
    let characterSpacing: Double
    let fastPrefix: Bool

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            ReaderPhraseText(
                tokens: Array(engine.tokens[engine.currentIndex..<min(engine.tokens.count, engine.currentIndex + engine.playbackStep)]),
                fontSize: fontSize * 0.72,
                font: font,
                characterSpacing: characterSpacing,
                fastPrefix: fastPrefix
            )
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 28)
            Text("\(engine.playbackStep)-word phrases")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { engine.togglePlayback() }
    }
}

private struct BookReaderPane: View {
    @EnvironmentObject private var store: LibraryStore
    @ObservedObject var engine: ReaderEngine
    let fontSize: Double
    let font: ReaderFont
    let boldText: Bool
    let margin: Double
    let lineSpacing: Double
    let characterSpacing: Double
    let wordSpacing: Double
    let justified: Bool
    let fastPrefix: Bool
    let flow: String
    let foreground: Color
    @Binding var annotationIndex: Int?

    var body: some View {
        let annotations = store.annotations(for: engine.bookID)
        if flow == "pages" {
            pagedReader(annotations: annotations)
        } else {
            scrollingReader(annotations: annotations)
        }
    }

    private func scrollingReader(annotations: [ReadingAnnotation]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: lineSpacing * 1.8) {
                    ForEach(engine.contentBlocks(in: 0..<engine.tokens.count)) { block in
                        contentBlock(block, annotations: annotations, imageMaxHeight: 320)
                    }
                }
                .padding(.horizontal, margin)
                .padding(.vertical, 40)
            }
            .onAppear { proxy.scrollTo(engine.currentIndex, anchor: .center) }
            .onChange(of: engine.currentIndex) { _, index in proxy.scrollTo(index, anchor: .center) }
        }
    }

    private func pagedReader(annotations: [ReadingAnnotation]) -> some View {
        let pages = pageRanges
        return TabView(selection: Binding(
            get: { min(engine.currentIndex / 160, max(pages.count - 1, 0)) },
            set: { page in
                guard pages.indices.contains(page) else { return }
                engine.navigate(to: pages[page].lowerBound)
            }
        )) {
            ForEach(pages.indices, id: \.self) { page in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: lineSpacing * 1.8) {
                        ForEach(engine.contentBlocks(in: pages[page])) { block in
                            contentBlock(block, annotations: annotations, imageMaxHeight: 300)
                        }
                    }
                    .padding(.horizontal, margin)
                    .padding(.vertical, 36)
                }
                .tag(page)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .automatic))
    }

    private var pageRanges: [Range<Int>] {
        stride(from: 0, to: engine.tokens.count, by: 160).map {
            $0..<min($0 + 160, engine.tokens.count)
        }
    }

    @ViewBuilder
    private func contentBlock(
        _ block: ReaderContentBlock,
        annotations: [ReadingAnnotation],
        imageMaxHeight: CGFloat
    ) -> some View {
        switch block {
        case .text(_, let range):
            WordWrapLayout(
                horizontalSpacing: fontSize * 0.24 + wordSpacing,
                verticalSpacing: lineSpacing,
                justified: justified
            ) {
                ForEach(range, id: \.self) { index in
                    bookWord(at: index, annotations: annotations)
                        .id(index)
                }
            }
        case .image(let image):
            InlineDocumentImageView(image: image, bookID: engine.bookID, maxHeight: imageMaxHeight)
        }
    }

    private func bookWord(at index: Int, annotations: [ReadingAnnotation]) -> some View {
        let token = engine.tokens[index]
        return ReaderWordText(
            token: token,
            fontSize: fontSize,
            font: font,
            boldText: boldText,
            fastPrefix: fastPrefix,
            characterSpacing: characterSpacing
        )
            .foregroundStyle(foreground)
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
            .background(annotationColor(at: index, annotations: annotations))
            .onTapGesture { engine.navigate(to: index) }
            .onLongPressGesture { annotationIndex = index }
    }

    private func annotationColor(at index: Int, annotations: [ReadingAnnotation]) -> Color {
        annotations.contains { $0.kind != .bookmark && ($0.startWordIndex...$0.endWordIndex).contains(index) }
            ? Color.yellow.opacity(0.28) : Color.clear
    }
}

private struct GuidedReaderPane: View {
    @StateObject private var paginationCache = GuidedPaginationCache()
    @ObservedObject var engine: ReaderEngine
    let fontSize: Double
    let font: ReaderFont
    let boldText: Bool
    let margin: Double
    let lineSpacing: Double
    let characterSpacing: Double
    let wordSpacing: Double
    let justified: Bool
    let fastPrefix: Bool
    let dimAmount: Double
    let highlightStyle: GuideHighlightStyle

    var body: some View {
        GeometryReader { geometry in
            let pages = paginationCache.pages(
                for: engine,
                size: geometry.size,
                fontSize: fontSize,
                font: font,
                boldText: boldText,
                margin: margin,
                lineSpacing: lineSpacing,
                characterSpacing: characterSpacing,
                wordSpacing: wordSpacing,
                justified: justified,
                fastPrefix: fastPrefix
            )
            let page = pageIndex(containing: engine.currentIndex, in: pages)

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: lineSpacing * 1.8) {
                    if pages.indices.contains(page) {
                        ForEach(engine.contentBlocks(in: pages[page])) { block in
                            guidedContentBlock(
                                block,
                                imageMaxHeight: min(190, geometry.size.height * 0.32)
                            )
                        }
                    }
                }
                .padding(.horizontal, margin)
                .padding(.top, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id("\(engine.currentChapterRange.lowerBound)-\(page)")

                HStack {
                    Text(engine.currentChapter?.title ?? "Guided reading")
                        .lineLimit(1)
                    Spacer()
                    Text("Chapter page \(page + 1) of \(max(pages.count, 1))")
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, margin)
                .padding(.bottom, 8)
            }
            .contentShape(Rectangle())
            .onTapGesture { engine.togglePlayback() }
        }
    }

    private func pageIndex(containing wordIndex: Int, in pages: [Range<Int>]) -> Int {
        pages.firstIndex(where: { $0.contains(wordIndex) }) ?? max(pages.count - 1, 0)
    }

    @ViewBuilder
    private func guidedContentBlock(_ block: ReaderContentBlock, imageMaxHeight: CGFloat) -> some View {
        switch block {
        case .text(_, let range):
            WordWrapLayout(
                horizontalSpacing: fontSize * 0.24 + wordSpacing,
                verticalSpacing: lineSpacing,
                justified: justified
            ) {
                ForEach(range, id: \.self) { index in
                    guidedWord(at: index)
                        .id(index)
                }
            }
        case .image(let image):
            InlineDocumentImageView(image: image, bookID: engine.bookID, maxHeight: imageMaxHeight)
        }
    }

    private func guidedWord(at index: Int) -> some View {
        let token = engine.tokens[index]
        let isFocused = index == engine.currentIndex
        return ReaderWordText(
            token: token,
            fontSize: fontSize,
            font: font,
            boldText: boldText,
            fastPrefix: fastPrefix,
            characterSpacing: characterSpacing
        )
            .foregroundStyle(isFocused ? Color.primary : Color.primary.opacity(1 - dimAmount))
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(
                guideBackground(isFocused: isFocused),
                in: RoundedRectangle(cornerRadius: 4)
            )
            .overlay(alignment: .bottom) {
                if isFocused, highlightStyle == .underline {
                    Rectangle().fill(Color.accentColor).frame(height: 2)
                }
            }
    }

    private func guideBackground(isFocused: Bool) -> Color {
        guard isFocused else { return .clear }
        switch highlightStyle {
        case .spotlight: return Color.accentColor.opacity(0.22)
        case .marker: return Color.yellow.opacity(0.38)
        case .underline: return .clear
        }
    }
}

@MainActor
private final class GuidedPaginationCache: ObservableObject {
    private struct Key: Hashable {
        let chapterLowerBound: Int
        let chapterUpperBound: Int
        let width: Int
        let height: Int
        let fontSize: Int
        let fontName: String
        let boldText: Bool
        let margin: Int
        let lineSpacing: Int
        let characterSpacing: Int
        let wordSpacing: Int
        let justified: Bool
        let fastPrefix: Bool
    }

    private var cachedPages: [Key: [Range<Int>]] = [:]

    func pages(
        for engine: ReaderEngine,
        size: CGSize,
        fontSize: Double,
        font: ReaderFont,
        boldText: Bool,
        margin: Double,
        lineSpacing: Double,
        characterSpacing: Double,
        wordSpacing: Double,
        justified: Bool,
        fastPrefix: Bool
    ) -> [Range<Int>] {
        let chapter = engine.currentChapterRange
        guard !chapter.isEmpty else { return [] }
        let key = Key(
            chapterLowerBound: chapter.lowerBound,
            chapterUpperBound: chapter.upperBound,
            width: Int(size.width.rounded()),
            height: Int(size.height.rounded()),
            fontSize: Int((fontSize * 10).rounded()),
            fontName: font.rawValue,
            boldText: boldText,
            margin: Int((margin * 10).rounded()),
            lineSpacing: Int((lineSpacing * 10).rounded()),
            characterSpacing: Int((characterSpacing * 100).rounded()),
            wordSpacing: Int((wordSpacing * 10).rounded()),
            justified: justified,
            fastPrefix: fastPrefix
        )
        if let pages = cachedPages[key] { return pages }

        if cachedPages.count >= 24 { cachedPages.removeAll(keepingCapacity: true) }
        let pages = makePages(
            for: engine,
            chapter: chapter,
            size: size,
            fontSize: CGFloat(fontSize),
            font: font,
            boldText: boldText,
            margin: CGFloat(margin),
            lineSpacing: CGFloat(lineSpacing),
            characterSpacing: CGFloat(characterSpacing),
            wordSpacing: CGFloat(wordSpacing),
            fastPrefix: fastPrefix
        )
        cachedPages[key] = pages
        return pages
    }

    private func makePages(
        for engine: ReaderEngine,
        chapter: Range<Int>,
        size: CGSize,
        fontSize: CGFloat,
        font: ReaderFont,
        boldText: Bool,
        margin: CGFloat,
        lineSpacing: CGFloat,
        characterSpacing: CGFloat,
        wordSpacing: CGFloat,
        fastPrefix: Bool
    ) -> [Range<Int>] {
        let regularFont = font.uiFont(size: fontSize, weight: boldText ? .semibold : .regular)
        let emphasizedFont = font.uiFont(size: fontSize, weight: .semibold)
        let availableWidth = max(120, size.width - margin * 2)
        let lineHeight = max(regularFont.lineHeight + lineSpacing + 2, 14)
        let maxLines = max(2, Int(max(60, size.height - 70) / lineHeight))
        let spaceWidth = fontSize * 0.24 + wordSpacing
        let imageHeight = min(190, size.height * 0.32)
        let baseImageLines = max(3, Int(ceil(imageHeight / lineHeight)) + 1)
        var imageLineCosts: [Int: Int] = [:]

        for image in engine.images {
            let anchor: Int
            if chapter.contains(image.anchorWordIndex) {
                anchor = image.anchorWordIndex
            } else if chapter.upperBound == engine.tokens.count,
                      image.anchorWordIndex >= chapter.upperBound {
                anchor = max(chapter.lowerBound, chapter.upperBound - 1)
            } else {
                continue
            }
            let captionLines = image.altText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? 2 : 0
            imageLineCosts[anchor, default: 0] += baseImageLines + captionLines
        }

        var pages: [Range<Int>] = []
        var pageStart = chapter.lowerBound
        var line = 1
        var lineWidth: CGFloat = 0

        for index in chapter {
            if let requiredLines = imageLineCosts[index] {
                if lineWidth > 0 {
                    line += 1
                    lineWidth = 0
                }
                if line + requiredLines - 1 > maxLines, index > pageStart {
                    pages.append(pageStart..<index)
                    pageStart = index
                    line = 1
                }
                line += requiredLines
            }

            let token = engine.tokens[index]
            let tokenFont = token.isEmphasized ? emphasizedFont : regularFont
            let characters = Array(token.text)
            let measuredWidth: CGFloat
            if fastPrefix, !characters.isEmpty {
                let prefixCount = min(2, characters.count)
                let prefix = String(characters.prefix(prefixCount))
                let remainder = String(characters.dropFirst(prefixCount))
                let prefixFont = font.uiFont(size: fontSize, weight: .bold)
                measuredWidth = (prefix as NSString).size(withAttributes: [.font: prefixFont]).width
                    + (remainder as NSString).size(withAttributes: [.font: tokenFont]).width
            } else {
                measuredWidth = (token.text as NSString).size(withAttributes: [.font: tokenFont]).width
            }
            let wordWidth = min(
                availableWidth,
                max(
                    fontSize * 0.55,
                    measuredWidth + max(0, CGFloat(characters.count - 1)) * characterSpacing + 6
                )
            )

            if index > pageStart, token.startsParagraph {
                line += 1
                lineWidth = 0
            }
            if lineWidth > 0, lineWidth + spaceWidth + wordWidth > availableWidth {
                line += 1
                lineWidth = 0
            }
            if line > maxLines, index > pageStart {
                pages.append(pageStart..<index)
                pageStart = index
                line = 1
                lineWidth = 0
            }
            lineWidth += (lineWidth > 0 ? spaceWidth : 0) + wordWidth
        }

        pages.append(pageStart..<chapter.upperBound)
        return pages
    }
}

private struct InlineDocumentImageView: View {
    @EnvironmentObject private var store: LibraryStore
    let image: DocumentImage
    let bookID: UUID
    let maxHeight: CGFloat

    var body: some View {
        VStack(spacing: 6) {
            if let renderedImage = store.inlineImage(image, bookID: bookID) {
                Image(uiImage: renderedImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: maxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel(image.altText ?? "Book image")
            } else {
                Label(image.altText ?? "Image unavailable", systemImage: "photo")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            if let caption = image.altText?.trimmingCharacters(in: .whitespacesAndNewlines), !caption.isEmpty {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct WordWrapLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat
    let justified: Bool

    private struct Line {
        var indices: [Int]
        var sizes: [CGSize]
        var naturalWidth: CGFloat
        var height: CGFloat
    }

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
        var lines: [Line] = []
        var current = Line(indices: [], sizes: [], naturalWidth: 0, height: 0)
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let proposedWidth = current.naturalWidth
                + (current.indices.isEmpty ? 0 : horizontalSpacing)
                + size.width
            if !current.indices.isEmpty, proposedWidth > width {
                lines.append(current)
                current = Line(indices: [], sizes: [], naturalWidth: 0, height: 0)
            }
            current.naturalWidth += (current.indices.isEmpty ? 0 : horizontalSpacing) + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
            current.sizes.append(size)
        }
        if !current.indices.isEmpty { lines.append(current) }

        var positions = Array(repeating: CGPoint.zero, count: subviews.count)
        var y: CGFloat = 0
        var usedWidth: CGFloat = 0
        for (lineIndex, line) in lines.enumerated() {
            let canJustify = justified
                && lineIndex < lines.count - 1
                && line.indices.count > 1
                && width.isFinite
            let spacing = canJustify
                ? horizontalSpacing + max(0, width - line.naturalWidth) / CGFloat(line.indices.count - 1)
                : horizontalSpacing
            var x: CGFloat = 0
            for offset in line.indices.indices {
                positions[line.indices[offset]] = CGPoint(x: x, y: y)
                x += line.sizes[offset].width
                if offset < line.indices.count - 1 { x += spacing }
            }
            usedWidth = max(usedWidth, x)
            y += line.height
            if lineIndex < lines.count - 1 { y += verticalSpacing }
        }

        return (CGSize(width: min(usedWidth, width), height: y), positions)
    }
}

private struct ReaderNavigationSheet: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var engine: ReaderEngine
    @State private var tab: NavigationTab = .contents
    @State private var query = ""

    private var searchResults: [Int] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }
        return engine.tokens.indices.filter {
            engine.tokens[$0].text.localizedCaseInsensitiveContains(cleaned)
        }.prefix(100).map { $0 }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Navigation", selection: $tab) {
                    ForEach(NavigationTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding()

                List {
                    switch tab {
                    case .contents:
                        ForEach(engine.chapters) { chapter in
                            Button {
                                engine.navigate(to: chapter.startWordIndex)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(chapter.title).foregroundStyle(.primary)
                                    Spacer()
                                    if chapter.id == engine.currentChapter?.id { Image(systemName: "location.fill") }
                                }
                            }
                        }
                    case .search:
                        ForEach(searchResults, id: \.self) { index in
                            Button {
                                engine.navigate(to: index)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(engine.tokens[index].text).font(.headline)
                                    Text(engine.excerpt(for: max(0, index - 5)...min(engine.tokens.count - 1, index + 12)))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                    case .annotations:
                        ForEach(store.annotations(for: engine.bookID)) { annotation in
                            Button {
                                engine.navigate(to: annotation.startWordIndex)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(annotation.kind.title, systemImage: annotation.kind.systemImage)
                                        .font(.headline)
                                    Text(annotation.note?.isEmpty == false ? annotation.note! : annotation.excerpt)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(3)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) { store.deleteAnnotation(annotation) } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .searchable(text: $query, prompt: "Search this book")
            }
            .navigationTitle("Book Navigation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

private enum NavigationTab: String, CaseIterable, Identifiable {
    case contents = "Contents"
    case search = "Search"
    case annotations = "Notes"
    var id: String { rawValue }
}

private struct AnnotationSheet: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var engine: ReaderEngine
    let wordIndex: Int
    @State private var note = ""

    private var sentenceRange: ClosedRange<Int> { engine.sentenceRange(containing: wordIndex) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Selection") {
                    Text(engine.excerpt(for: sentenceRange))
                }
                Section {
                    Button { save(.bookmark, range: wordIndex...wordIndex) } label: {
                        Label("Bookmark this location", systemImage: "bookmark")
                    }
                    Button { save(.highlight, range: sentenceRange) } label: {
                        Label("Highlight sentence", systemImage: "highlighter")
                    }
                }
                Section("Note") {
                    TextField("Add a thought…", text: $note, axis: .vertical)
                        .lineLimit(3...8)
                    Button("Save Note") { save(.note, range: sentenceRange) }
                        .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Annotate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cancel") { dismiss() } } }
        }
    }

    private func save(_ kind: AnnotationKind, range: ClosedRange<Int>) {
        store.addAnnotation(
            bookID: engine.bookID,
            kind: kind,
            range: range,
            excerpt: engine.excerpt(for: range),
            note: kind == .note ? note : nil
        )
        dismiss()
    }
}

private struct ComprehensionSheet: View {
    let chapter: DocumentChapter
    let submit: (Int) -> Void

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "brain.head.profile").font(.system(size: 42)).foregroundStyle(.tint)
            VStack(spacing: 6) {
                Text("Quick comprehension check").font(.title2.bold())
                Text("Before \(chapter.title), how well did you understand the previous section?")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                ForEach(1...5, id: \.self) { rating in
                    Button("\(rating)") { submit(rating) }
                        .buttonStyle(.borderedProminent)
                }
            }
            Text("1 = lost • 5 = completely clear").font(.caption).foregroundStyle(.secondary)
        }
        .padding(28)
        .presentationDetents([.medium])
    }
}

private extension AnnotationKind {
    var title: String {
        switch self {
        case .bookmark: return "Bookmark"
        case .highlight: return "Highlight"
        case .note: return "Note"
        }
    }
    var systemImage: String {
        switch self {
        case .bookmark: return "bookmark.fill"
        case .highlight: return "highlighter"
        case .note: return "note.text"
        }
    }
}

private extension ReaderFont {
    var design: Font.Design {
        switch self {
        case .fast, .rounded: return .rounded
        case .serif, .classic: return .serif
        case .monospaced: return .monospaced
        }
    }

    func swiftUIFont(size: CGFloat, weight: Font.Weight) -> Font {
        if self == .fast {
            let name: String
            if weight == .bold || weight == .heavy || weight == .black { name = "AvenirNext-Bold" }
            else if weight == .semibold { name = "AvenirNext-DemiBold" }
            else { name = "AvenirNext-Medium" }
            return .custom(name, fixedSize: size)
        }
        return .system(size: size, weight: weight, design: design)
    }

    func uiFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        if self == .fast {
            let name = weight.rawValue >= UIFont.Weight.semibold.rawValue
                ? "AvenirNext-DemiBold"
                : "AvenirNext-Medium"
            return UIFont(name: name, size: size) ?? UIFont.systemFont(ofSize: size, weight: weight)
        }
        if self == .monospaced {
            return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        }
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        let systemDesign: UIFontDescriptor.SystemDesign = self == .rounded ? .rounded : .serif
        guard let descriptor = base.fontDescriptor.withDesign(systemDesign) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }
}

private extension ReaderTheme {
    var backgroundColor: Color {
        switch self {
        case .system: return Color(uiColor: .systemBackground)
        case .paper: return Color(red: 0.98, green: 0.97, blue: 0.93)
        case .sepia: return Color(red: 0.94, green: 0.88, blue: 0.75)
        case .night: return Color(red: 0.07, green: 0.07, blue: 0.08)
        }
    }

    var foregroundColor: Color {
        switch self {
        case .system: return .primary
        case .paper: return Color(red: 0.16, green: 0.15, blue: 0.13)
        case .sepia: return Color(red: 0.22, green: 0.16, blue: 0.09)
        case .night: return Color(red: 0.88, green: 0.88, blue: 0.9)
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .paper, .sepia: return .light
        case .night: return .dark
        }
    }
}
