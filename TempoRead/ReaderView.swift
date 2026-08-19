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
        .task { await loadEngine() }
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
            if engine.showControls {
                topBar(engine: engine, book: book)
            }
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
                        dimAmount: guideDimAmount
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .highPriorityGesture(
                TapGesture(count: 2).onEnded {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        engine.showControls.toggle()
                    }
                }
            )
            if engine.showControls {
                bottomControls(engine: engine)
            }
        }
        .environmentObject(engine)
        .background {
            HardwareVolumeWPMControl { delta in
                guard scenePhase == .active else { return }
                changeWPM(engine, by: delta)
            }
            .frame(width: 1, height: 1)
        }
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
                Text("\(engine.chapterProgressPercent)% • \(engine.chapterTimeRemainingLabel)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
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
                    TypographyPreview(
                        fontSize: engine.mode == .rsvp || engine.mode == .phrase
                            ? min(38, max(16, rsvpFontSize * 0.55))
                            : guidedFontSize,
                        font: readerFont,
                        boldText: readerBoldText,
                        fastPrefix: readerFastPrefix,
                        characterSpacing: readerCharacterSpacing,
                        wordSpacing: readerWordSpacing,
                        lineSpacing: readerLineSpacing,
                        justified: readerJustified
                    )
                    Picker("Font", selection: $fontName) {
                        ForEach(ReaderFont.allCases) { font in Text(font.rawValue).tag(font.rawValue) }
                    }
                    Toggle("Bold text", isOn: $readerBoldText)
                    Toggle("Bold first 2 letters", isOn: $readerFastPrefix)
                    LabeledContent("Text size") {
                        HStack(spacing: 10) {
                            Button { changeTextSize(for: engine.mode, by: -1) } label: {
                                Image(systemName: "minus").frame(width: 28, height: 28)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Decrease text size")
                            Text("\(Int(engine.mode == .rsvp || engine.mode == .phrase ? rsvpFontSize : guidedFontSize))")
                                .frame(minWidth: 28)
                                .monospacedDigit()
                            Button { changeTextSize(for: engine.mode, by: 1) } label: {
                                Image(systemName: "plus").frame(width: 28, height: 28)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Increase text size")
                        }
                    }
                    Slider(
                        value: engine.mode == .rsvp || engine.mode == .phrase ? $rsvpFontSize : $guidedFontSize,
                        in: engine.mode == .rsvp || engine.mode == .phrase ? 24...84 : 10...38,
                        step: 1
                    )
                    .accessibilityLabel("Text size")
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
        let metrics = store.metrics(for: book.id)
        return NavigationStack {
            List {
                Section("Progress") {
                    LabeledContent("Through book", value: "\(book.progressPercent)%")
                    LabeledContent("Words read", value: metrics.wordsRead.formatted())
                    LabeledContent("Current word", value: "\(engine.currentIndex.formatted()) of \(book.totalWords.formatted())")
                    LabeledContent("Pages read", value: String(format: "%.1f of %d", book.pagesRead, book.pageCount))
                }
                Section("Reading metrics") {
                    LabeledContent("Average WPM", value: "\(metrics.averageWPM)")
                    LabeledContent("Time spent", value: metrics.readingSeconds.shortDuration)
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

    private func loadEngine() async {
        await store.waitUntilLoaded()
        guard holder.engine == nil, let book = store.book(id: bookID) else { return }
        do {
            let document = try await store.document(for: book)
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

private struct TypographyPreview: View {
    let fontSize: Double
    let font: ReaderFont
    let boldText: Bool
    let fastPrefix: Bool
    let characterSpacing: Double
    let wordSpacing: Double
    let lineSpacing: Double
    let justified: Bool

    private let paragraphs: [[ReadingToken]] = [
        [
            ReadingToken(text: "Readable", isEmphasized: false, isItalic: false, startsParagraph: true),
            ReadingToken(text: "bold", isEmphasized: true, isItalic: false, startsParagraph: false),
            ReadingToken(text: "and", isEmphasized: false, isItalic: false, startsParagraph: false),
            ReadingToken(text: "italic", isEmphasized: false, isItalic: true, startsParagraph: false),
            ReadingToken(text: "text", isEmphasized: false, isItalic: false, startsParagraph: false),
            ReadingToken(text: ":", isEmphasized: false, isItalic: false, startsParagraph: false),
            ReadingToken(text: "at", isEmphasized: false, isItalic: false, startsParagraph: false),
            ReadingToken(text: "your", isEmphasized: false, isItalic: false, startsParagraph: false),
            ReadingToken(text: "pace.", isEmphasized: false, isItalic: false, startsParagraph: false)
        ],
        [
            ReadingToken(text: "Spacing", isEmphasized: false, isItalic: false, startsParagraph: true),
            ReadingToken(text: "updates", isEmphasized: false, isItalic: false, startsParagraph: false),
            ReadingToken(text: "live", isEmphasized: true, isItalic: false, startsParagraph: false),
            ReadingToken(text: "as", isEmphasized: false, isItalic: false, startsParagraph: false),
            ReadingToken(text: "you", isEmphasized: false, isItalic: false, startsParagraph: false),
            ReadingToken(text: "adjust", isEmphasized: false, isItalic: false, startsParagraph: false),
            ReadingToken(text: "it.", isEmphasized: false, isItalic: false, startsParagraph: false)
        ]
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing * 1.5) {
            ForEach(paragraphs.indices, id: \.self) { paragraphIndex in
                WordWrapLayout(
                    horizontalSpacing: fontSize * 0.24 + wordSpacing,
                    verticalSpacing: lineSpacing,
                    justified: justified
                ) {
                    ForEach(paragraphs[paragraphIndex].indices, id: \.self) { tokenIndex in
                        let token = paragraphs[paragraphIndex][tokenIndex]
                        ReaderWordText(
                            token: token,
                            fontSize: fontSize,
                            font: font,
                            boldText: boldText,
                            fastPrefix: fastPrefix,
                            characterSpacing: characterSpacing
                        )
                        .foregroundStyle(.black)
                        .layoutValue(key: AttachesToPreviousLayoutKey.self, value: token.attachesToPrevious)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(0.08))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Live typography preview")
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
