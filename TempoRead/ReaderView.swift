import SwiftUI
import Combine
import UIKit
import AVFoundation
import MediaPlayer
import UniformTypeIdentifiers

struct ReaderView: View {
    private enum Sheet: Hashable, Identifiable {
        case speed, listening, details, navigation, appearance
        case annotation(ClosedRange<Int>)

        var id: Self { self }
    }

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
    @AppStorage("readerBottomPadding") private var readerBottomPadding = 2.0
    @AppStorage("readerLineSpacing") private var readerLineSpacing = 8.0
    @AppStorage("readerCharacterSpacing") private var readerCharacterSpacing = 0.0
    @AppStorage("readerWordSpacing") private var readerWordSpacing = 2.0
    @AppStorage("readerJustified") private var readerJustified = false
    @AppStorage("readerBoldText") private var readerBoldText = false
    @AppStorage("readerFastPrefix") private var readerFastPrefix = false
    @AppStorage("bookFlow") private var bookFlow = BookFlow.scroll
    @AppStorage("bookReadingPace") private var bookReadingPace = 250
    @AppStorage("calibrateBookReadingPace") private var calibrateBookReadingPace = true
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
    @AppStorage("phraseSize") private var phraseSize = 3

    let bookID: UUID
    @StateObject private var holder = EngineHolder()
    @State private var sheet: Sheet?
    @State private var textSelection: BookTextSelection?
    @State private var loadError: String?
    @State private var showBookStatsResetConfirmation = false

    private var theme: ReaderTheme { ReaderTheme(rawValue: themeName) ?? .system }
    private var effectiveBookReadingPace: Int {
        calibrateBookReadingPace ? store.calibratedBookPace(fallback: bookReadingPace) : bookReadingPace
    }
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
    private var pageStyle: ReaderPageStyle {
        ReaderPageStyle(
            fontSize: guidedFontSize,
            font: readerFont,
            boldText: readerBoldText,
            margin: readerMargin,
            bottomPadding: readerBottomPadding,
            lineSpacing: readerLineSpacing,
            characterSpacing: readerCharacterSpacing,
            wordSpacing: readerWordSpacing,
            justified: readerJustified,
            fastPrefix: readerFastPrefix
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
        .onAppear { applyOrientationLock(orientationLock) }
        .onChange(of: orientationLockName) { _, _ in applyOrientationLock(orientationLock) }
        .onDisappear {
            holder.engine?.finishSession()
            applyOrientationLock(.system)
        }
        .preferredColorScheme(theme.preferredColorScheme)
        .statusBarHidden(true)
        .overlay {
            Color.black.opacity(max(0, 1 - readerBrightness) * 0.65)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func reader(engine: ReaderEngine, book: BookRecord) -> some View {
        ZStack {
            Group {
                switch engine.mode {
                case .book:
                    BookReaderPane(
                        engine: engine,
                        style: pageStyle,
                        flow: bookFlow,
                        pace: effectiveBookReadingPace,
                        foreground: theme.foregroundColor,
                        textSelection: $textSelection
                    )
                case .rsvp:
                    RSVPReaderPane(
                        engine: engine,
                        fontSize: rsvpFontSize,
                        font: readerFont,
                        characterSpacing: readerCharacterSpacing,
                        fastPrefix: readerFastPrefix
                    )
                case .phrase:
                    PhraseReaderPane(
                        engine: engine,
                        fontSize: rsvpFontSize,
                        font: readerFont,
                        characterSpacing: readerCharacterSpacing,
                        fastPrefix: readerFastPrefix
                    )
                case .guided, .listen:
                    GuidedReaderPane(
                        engine: engine,
                        style: pageStyle,
                        foreground: theme.foregroundColor,
                        dimAmount: guideDimAmount
                    )
                    .padding(.top, engine.mode == .listen && engine.showControls ? 56 : 0)
                    .padding(.bottom, engine.mode == .listen && engine.showControls ? 104 : 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .highPriorityGesture(
                readerTapGesture(engine: engine),
                including: engine.mode == .book ? .subviews : .all
            )
            .simultaneousGesture(
                readerTapGesture(engine: engine),
                including: engine.mode == .book && textSelection == nil ? .all : .subviews
            )
            if engine.mode == .book, let textSelection {
                VStack {
                    selectionControls(engine: engine, selection: textSelection)
                    Spacer(minLength: 0)
                }
                .zIndex(2)
            } else if engine.showControls {
                readerChrome(engine: engine, book: book)
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .environmentObject(engine)
        .onChange(of: engine.mode) { _, _ in textSelection = nil }
        .onChange(of: scenePhase == .active && (engine.mode != .book || sheet == nil), initial: true) { _, active in
            engine.setReaderActive(active)
        }
        .background {
            if engine.mode != .listen {
                HardwareVolumeWPMControl { delta in
                    guard scenePhase == .active, engine.mode != .listen else { return }
                    changeWPM(engine, by: delta)
                }
                .frame(width: 1, height: 1)
            }
        }
        .alert("Unable to play speech", isPresented: Binding(
            get: { sheet == nil && engine.speechError != nil },
            set: { if !$0 { engine.speechError = nil } }
        )) { Button("OK") { engine.speechError = nil } }
        message: { Text(engine.speechError ?? "") }
        .sheet(item: $sheet) { presented in
            switch presented {
            case .speed: speedSheet(engine: engine)
            case .listening: ListenSettings(engine: engine)
            case .details: bookInfo(book: book, engine: engine)
            case .navigation: ReaderNavigationSheet(engine: engine)
            case .appearance: appearanceSheet(engine: engine)
            case .annotation(let range): AnnotationSheet(engine: engine, range: range)
            }
        }
    }

    private func selectionControls(engine: ReaderEngine, selection: BookTextSelection) -> some View {
        VStack(spacing: 4) {
            Text("Tap another word to extend the selection")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("Cancel") { textSelection = nil }
                Spacer()
                Button("Listen Here") {
                    textSelection = nil
                    engine.listen(from: selection.range.lowerBound)
                }
                Button("Annotate") {
                    sheet = .annotation(selection.range)
                    textSelection = nil
                }
                Button("Highlight") {
                    store.addAnnotation(
                        bookID: engine.bookID,
                        kind: .highlight,
                        range: selection.range,
                        excerpt: engine.excerpt(for: selection.range)
                    )
                    textSelection = nil
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private func readerChrome(engine: ReaderEngine, book: BookRecord) -> some View {
        VStack(spacing: 0) {
            topBar(engine: engine, book: book)
            Spacer(minLength: 0)
            bottomControls(engine: engine)
        }
        .allowsHitTesting(true)
    }

    private func readerTapGesture(engine: ReaderEngine) -> some Gesture {
        TapGesture(count: 2)
            .exclusively(before: TapGesture(count: 1))
            .onEnded { tap in
                switch tap {
                case .first:
                    if engine.mode == .book {
                        engine.mode = .guided
                        storedMode = ReadingMode.guided.rawValue
                    }
                    engine.togglePlayback()
                case .second:
                    withAnimation(.easeInOut(duration: 0.18)) {
                        engine.showControls.toggle()
                    }
                }
            }
    }

    private func topBar(engine: ReaderEngine, book: BookRecord) -> some View {
        let pages = engine.chapterPagesRemaining
        let pageLabel = "\(pages) \(pages == 1 ? "page" : "pages")"
        let chapterLabel = "\(engine.currentChapter?.title ?? "Reading") • \(pageLabel)"
        let detail = engine.mode.isSpeedReading
            ? "\(chapterLabel) • \(engine.chapterTimeRemainingLabel(atWPM: engine.wpm))"
            : chapterLabel
        return HStack(spacing: 10) {
            Button {
                closeReader(engine)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 36, height: 36)
                    .background(.thinMaterial, in: Circle())
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).font(.headline).lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button { sheet = .navigation } label: {
                Image(systemName: "list.bullet")
                    .frame(width: 32, height: 36)
            }
            Menu {
                Button { engine.navigateBack() } label: { Label("Go Back", systemImage: "arrow.uturn.backward") }
                    .disabled(!engine.canNavigateBack)
                Button { engine.navigateForward() } label: { Label("Return Forward", systemImage: "arrow.uturn.forward") }
                    .disabled(!engine.canNavigateForward)
                Button { addBookmark(engine: engine) } label: { Label("Add Bookmark", systemImage: "bookmark") }
                Button { sheet = .appearance } label: { Label("Themes & Settings", systemImage: "textformat.size") }
                Button { sheet = .details } label: { Label("Book Details", systemImage: "info.circle") }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 32, height: 36)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private func closeReader(_ engine: ReaderEngine) {
        engine.finishSession()
        storedWPM = engine.wpm
        dismiss()
    }

    private func bottomControls(engine: ReaderEngine) -> some View {
        VStack(spacing: 8) {
            Picker("Mode", selection: $holder.modeBinding) {
                ForEach(ReadingMode.allCases) { mode in Text(mode.shortLabel).tag(mode) }
            }
            .pickerStyle(.segmented)
            .onChange(of: holder.modeBinding) { _, mode in storedMode = mode.rawValue }

            if engine.mode != .book {
                HStack(spacing: 12) {
                    Button {
                        if engine.mode == .listen { engine.skipSentence(forward: false) }
                        else { engine.jump(by: -25) }
                    } label: {
                        Image(systemName: "gobackward").frame(width: 36, height: 36)
                    }
                    .accessibilityLabel(engine.mode == .listen ? "Replay sentence" : "Back 25 words")

                    Button { engine.togglePlayback() } label: {
                        Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: 44, height: 44)
                            .background(.tint, in: Circle())
                            .foregroundStyle(Color(uiColor: .systemBackground))
                    }
                    .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")

                    Button {
                        if engine.mode == .listen { engine.skipSentence(forward: true) }
                        else { engine.jump(by: 25) }
                    } label: {
                        Image(systemName: "goforward").frame(width: 36, height: 36)
                    }
                    .accessibilityLabel(engine.mode == .listen ? "Next sentence" : "Forward 25 words")

                    Spacer()
                    if engine.mode == .listen {
                        Button { sheet = .listening } label: {
                            Label(engine.rateLabel, systemImage: engine.sleepDeadline == nil ? "waveform" : "moon.fill")
                                .font(.subheadline.monospacedDigit())
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Voice, speed and sleep timer")
                    } else {
                        Button { sheet = .speed } label: {
                            Text("\(engine.wpm) WPM")
                                .font(.caption.monospacedDigit())
                                .padding(.horizontal, 10)
                                .frame(height: 34)
                        }
                        .buttonStyle(.bordered)
                    }

                    Button { sheet = .appearance } label: {
                        Image(systemName: "textformat.size").frame(width: 34, height: 34)
                    }
                }
            } else {
                HStack {
                    Spacer()
                    Button { addBookmark(engine: engine) } label: { Image(systemName: "bookmark") }
                    Button { sheet = .appearance } label: { Image(systemName: "textformat.size") }
                }
                .frame(height: 32)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
                        LabeledContent("Bottom padding", value: "\(Int(readerBottomPadding)) px")
                            .font(.caption)
                        Slider(value: $readerBottomPadding, in: 0...150, step: 1)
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
                        Label("Scroll", systemImage: "scroll").tag(BookFlow.scroll)
                        Label("Pages", systemImage: "book.pages").tag(BookFlow.pages)
                    }
                    .pickerStyle(.segmented)
                    Picker("Orientation", selection: $orientationLockName) {
                        ForEach(ReaderOrientationLock.allCases) { option in Text(option.rawValue).tag(option.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Stepper("Starting pace: \(bookReadingPace) WPM", value: $bookReadingPace, in: 50...600, step: 10)
                    Toggle("Calibrate Book pace", isOn: $calibrateBookReadingPace)
                    LabeledContent("Pace used", value: "\(effectiveBookReadingPace) WPM")
                } header: {
                    Text("Book word estimates")
                } footer: {
                    Text("Visible words qualify after the time it would take to read them at three times this pace, with a three-second minimum.")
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
                    Stepper("Phrase size: \(phraseSize) words", value: $phraseSize, in: 2...5)
                        .onChange(of: phraseSize) { _, value in engine.phraseSize = value }
                }
            }
            .navigationTitle("Themes & Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { sheet = nil } } }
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
        readerBottomPadding = 2
        readerLineSpacing = 8
        readerCharacterSpacing = 0
        readerWordSpacing = 2
        readerJustified = false
        readerBoldText = false
        readerFastPrefix = false
        readerBrightness = 1
        bookFlow = .scroll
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
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { sheet = nil } } }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func bookInfo(book: BookRecord, engine: ReaderEngine) -> some View {
        NavigationStack {
            let metrics = store.readingMetrics(for: book.id)
            let playback = metrics.playback
            let readingSeconds = metrics.totalSeconds + engine.unrecordedReadingSeconds
            let chapters = store.chapterMetrics(for: book.id)
            List {
                Section("Progress") {
                    LabeledContent("Through book", value: "\(book.progressPercent)%")
                    LabeledContent("Current word", value: "\(engine.currentIndex.formatted()) of \(book.totalWords.formatted())")
                }
                Section("Lifetime metrics") {
                    LabeledContent("Time spent", value: readingSeconds.shortDuration)
                    LabeledContent("Listening time", value: (metrics.listening.seconds + engine.pendingListening.seconds).shortDuration)
                    LabeledContent("Words heard", value: (metrics.listening.words + engine.pendingListening.words).formatted())
                    LabeledContent("Estimated Book words", value: metrics.estimatedBookWords.formatted())
                    LabeledContent("Playback words", value: playback.words.formatted())
                    LabeledContent("Playback pace", value: playback.paceLabel)
                    if playback.averageWPM > 0 {
                        LabeledContent(
                            "Time left at playback pace",
                            value: "\(engine.estimatedMinutesRemaining(atWPM: playback.averageWPM)) min"
                        )
                    }
                }
                if !chapters.isEmpty {
                    Section("Chapters") {
                        ForEach(chapters) { chapter in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(chapter.chapterTitle).font(.subheadline).lineLimit(1)
                                Text(chapter.readingSeconds.shortDuration)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if chapter.playback.words > 0 {
                                    Text("Playback \(chapter.playback.paceLabel) • \(chapter.playback.words.formatted()) words")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Section("File") {
                    LabeledContent("Format", value: book.format.label)
                    LabeledContent("Source", value: book.sourceFileName)
                }
                Section {
                    Button("Reset reading statistics", role: .destructive) {
                        showBookStatsResetConfirmation = true
                    }
                } footer: {
                    Text("Keeps your reading position, bookmarks, highlights, and notes.")
                }
            }
            .navigationTitle("Book details")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog(
                "Reset statistics for this book?",
                isPresented: $showBookStatsResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Reset reading statistics", role: .destructive) {
                    store.resetReadingStats(for: book.id)
                    engine.resetCurrentSessionStats(bookPace: effectiveBookReadingPace)
                }
                Button("Cancel", role: .cancel) {}
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { sheet = nil } } }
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
                    firstLineIndent: fontSize * 1.5,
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
                .frame(maxWidth: .infinity, alignment: .leading)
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

private struct HardwareVolumeWPMControl: UIViewControllerRepresentable {
    let onChange: (Int) -> Void

    func makeUIViewController(context: Context) -> HardwareVolumeObserverController {
        HardwareVolumeObserverController(onChange: onChange)
    }

    func updateUIViewController(_ controller: HardwareVolumeObserverController, context: Context) {
        controller.onChange = onChange
    }

    static func dismantleUIViewController(_ controller: HardwareVolumeObserverController, coordinator: ()) {
        controller.stopObserving()
    }
}

private final class HardwareVolumeObserverController: UIViewController {
    var onChange: (Int) -> Void

    private let audioSession = AVAudioSession.sharedInstance()
    private let volumeView = MPVolumeView(frame: .zero)
    private var observation: NSKeyValueObservation?
    private var originalVolume: Float?
    private var isRecentring = false

    init(onChange: @escaping (Int) -> Void) {
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.isUserInteractionEnabled = false
        volumeView.showsRouteButton = false
        volumeView.showsVolumeSlider = true
        volumeView.alpha = 0.01
        volumeView.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        view.addSubview(volumeView)
        startObserving()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        recentreVolume()
    }

    private func startObserving() {
        guard observation == nil else { return }
        try? audioSession.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? audioSession.setActive(true)
        originalVolume = audioSession.outputVolume
        observation = audioSession.observe(\.outputVolume, options: [.old, .new]) { [weak self] _, change in
            guard let self,
                  let oldValue = change.oldValue,
                  let newValue = change.newValue,
                  abs(newValue - oldValue) > 0.001 else { return }
            DispatchQueue.main.async {
                guard self.observation != nil, !self.isRecentring else { return }
                self.onChange(newValue > oldValue ? 10 : -10)
                self.recentreVolume()
            }
        }
        DispatchQueue.main.async { [weak self] in self?.recentreVolume() }
    }

    private func recentreVolume() {
        guard observation != nil else { return }
        guard let slider = volumeView.subviews.compactMap({ $0 as? UISlider }).first else { return }
        isRecentring = true
        slider.setValue(0.5, animated: false)
        slider.sendActions(for: .valueChanged)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.isRecentring = false
        }
    }

    func stopObserving() {
        observation?.invalidate()
        observation = nil
        if let originalVolume,
           let slider = volumeView.subviews.compactMap({ $0 as? UISlider }).first {
            slider.setValue(originalVolume, animated: false)
            slider.sendActions(for: .valueChanged)
        }
        try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
    }

    deinit { observation?.invalidate() }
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
        .fixedSize(horizontal: true, vertical: true)
        .padding(.vertical, ReaderTextMetrics.verticalPadding)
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
                if engine.showControls {
                    Text("Double-tap anywhere to \(engine.isPlaying ? "pause" : "read")")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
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
            if engine.showControls {
                Text("\(engine.playbackStep)-word phrases")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}

private struct BookTextSelection {
    let anchor: Int
    var end: Int

    var range: ClosedRange<Int> { min(anchor, end)...max(anchor, end) }
}

private enum BookFlow: String {
    case scroll, pages
}

private struct BookReaderPane: View {
    private enum ScrollLanding {
        case seeking(Int)
        case reading(from: Int?)

        var firstWord: Int? {
            if case .reading(let word) = self { return word }
            return nil
        }
    }

    @StateObject private var paginationCache = ReaderPaginator()
    @State private var landing = ScrollLanding.seeking(0)
    @State private var scrollRevision: Int?
    @State private var visibleScrollWords: Set<Int> = []
    @EnvironmentObject private var store: LibraryStore
    @ObservedObject var engine: ReaderEngine
    let style: ReaderPageStyle
    let flow: BookFlow
    let pace: Int
    let foreground: Color
    @Binding var textSelection: BookTextSelection?

    private var contentBottomPadding: CGFloat { CGFloat(style.bottomPadding) + ReaderPageLayout.footerClearance }

    var body: some View {
        let annotations = store.annotations(for: engine.bookID)
        GeometryReader { geometry in
            let pages = paginationCache.pages(
                for: engine, range: 0..<engine.tokens.count, configuration: style.configuration(viewportSize: geometry.size)
            )
            Group {
                switch flow {
                case .pages:
                    pagedReader(pages: pages, annotations: annotations, imageMaxHeight: min(190, geometry.size.height * 0.32))
                case .scroll:
                    scrollingReader(annotations: annotations, viewportHeight: geometry.size.height - ReaderPageLayout.footerClearance)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                relativePageFooter(current: pageIndex(containing: engine.currentIndex, in: pages) + 1, total: max(pages.count, 1))
            }
            .task(id: pages) { engine.setViewportPages(pages) }
        }
    }

    private func scrollingReader(annotations: [ReadingAnnotation], viewportHeight: CGFloat) -> some View {
        let blocks = engine.contentBlocks(in: 0..<engine.tokens.count)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: style.lineSpacing * 1.5) {
                    ForEach(blocks) { block in
                        contentBlock(block, annotations: annotations, imageMaxHeight: 320, scrollViewportHeight: viewportHeight)
                            .id(block.id)
                    }
                }
                .padding(.horizontal, style.margin)
                .padding(.top, 16)
                .padding(.bottom, contentBottomPadding)
            }
            .coordinateSpace(name: "book-scroll")
            .onChange(of: engine.bookNavigationRevision, initial: true) { _, revision in
                positionScroll(revision: revision, blocks: blocks, proxy: proxy)
            }
            .onPreferenceChange(BookVisibleWordsKey.self) { visible in
                visibleScrollWords = visible
                showScrollingBookWords(visible)
            }
        }
    }

    private func positionScroll(revision: Int, blocks: [ReaderContentBlock], proxy: ScrollViewProxy) {
        let index = engine.currentIndex
        landing = .seeking(index)
        // A distant word belongs to a paragraph the lazy stack may not have built yet.
        if let block = blocks.first(where: { block in
            guard case .text(_, let words) = block else { return false }
            return words.contains(index)
        }) {
            proxy.scrollTo(block.id, anchor: .top)
        }
        DispatchQueue.main.async {
            guard engine.bookNavigationRevision == revision else { return }
            proxy.scrollTo(index, anchor: .center)
            scrollRevision = revision
            showScrollingBookWords(visibleScrollWords)
        }
    }

    private func showScrollingBookWords(_ visible: Set<Int>) {
        guard scrollRevision == engine.bookNavigationRevision else { return }
        let centerWord: Int?
        switch landing {
        case .seeking(let word):
            guard visible.contains(word) else { return }
            landing = .reading(from: word)
            centerWord = nil
        case .reading(let word):
            if let word, !visible.isEmpty, !visible.contains(word) { landing = .reading(from: nil) }
            let ordered = visible.sorted()
            centerWord = ordered.isEmpty ? nil : ordered[ordered.count / 2]
        }
        engine.showBookWords(visible.filter { $0 >= (landing.firstWord ?? 0) }, pace: pace)
        if let centerWord { engine.trackBookScroll(centerWord: centerWord) }
    }

    private func pagedReader(
        pages: [Range<Int>],
        annotations: [ReadingAnnotation],
        imageMaxHeight: CGFloat
    ) -> some View {
        let currentPage = pages.isEmpty ? 0..<0 : pages[pageIndex(containing: engine.currentIndex, in: pages)]
        let firstEligible = min(max(engine.currentIndex, currentPage.lowerBound), currentPage.upperBound)
        let visibleWords = firstEligible..<currentPage.upperBound
        return TabView(selection: Binding(
            get: { pageIndex(containing: engine.currentIndex, in: pages) },
            set: { page in
                guard pages.indices.contains(page) else { return }
                engine.trackBookPosition(at: pages[page].lowerBound)
            }
        )) {
            ForEach(pages.indices, id: \.self) { page in
                VStack(alignment: .leading, spacing: style.lineSpacing * 1.5) {
                    ForEach(engine.contentBlocks(in: pages[page])) { block in
                        contentBlock(block, annotations: annotations, imageMaxHeight: imageMaxHeight)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, style.margin)
                .padding(.top, 16)
                .padding(.bottom, contentBottomPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .tag(page)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .onChange(of: visibleWords, initial: true) { _, words in
            engine.showBookWords(Set(words), pace: pace)
        }
    }

    private func contentBlock(
        _ block: ReaderContentBlock, annotations: [ReadingAnnotation],
        imageMaxHeight: CGFloat, scrollViewportHeight: CGFloat? = nil
    ) -> some View {
        readerBlock(block, engine: engine, style: style, imageMaxHeight: imageMaxHeight) { index in
            bookWord(at: index, annotations: annotations, scrollViewportHeight: scrollViewportHeight)
        }
    }

    private func bookWord(
        at index: Int, annotations: [ReadingAnnotation], scrollViewportHeight: CGFloat?
    ) -> some View {
        let token = engine.tokens[index]
        return ReaderWordText(
            token: token,
            fontSize: style.fontSize,
            font: style.font,
            boldText: style.boldText,
            fastPrefix: style.fastPrefix,
            characterSpacing: style.characterSpacing
        )
            .foregroundStyle(foreground)
            .background(annotationColor(at: index, annotations: annotations))
            .background {
                if let scrollViewportHeight {
                    GeometryReader { geometry in
                        let midY = geometry.frame(in: .named("book-scroll")).midY
                        Color.clear.preference(
                            key: BookVisibleWordsKey.self,
                            value: midY >= 0 && midY < scrollViewportHeight ? [index] : []
                        )
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                LongPressGesture().exclusively(before: TapGesture())
                    .onEnded { gesture in
                        switch gesture {
                        case .first:
                            textSelection = BookTextSelection(anchor: index, end: index)
                        case .second:
                            textSelection?.end = index
                        }
                    }
            )
            .accessibilityAction(named: Text(textSelection == nil ? "Select word" : "Extend selection")) {
                if textSelection != nil {
                    textSelection?.end = index
                } else {
                    textSelection = BookTextSelection(anchor: index, end: index)
                }
            }
            .layoutValue(key: AttachesToPreviousLayoutKey.self, value: token.attachesToPrevious)
    }

    private func annotationColor(at index: Int, annotations: [ReadingAnnotation]) -> Color {
        if textSelection?.range.contains(index) == true {
            return Color.accentColor.opacity(0.35)
        }
        return annotations.contains { $0.kind != .bookmark && ($0.startWordIndex...$0.endWordIndex).contains(index) }
            ? Color.yellow.opacity(0.28) : Color.clear
    }
}

private struct BookVisibleWordsKey: PreferenceKey {
    static let defaultValue: Set<Int> = []

    static func reduce(value: inout Set<Int>, nextValue: () -> Set<Int>) {
        value.formUnion(nextValue())
    }
}

private func relativePageFooter(current: Int, total: Int) -> some View {
    Text("\(min(max(current, 1), max(total, 1))) / \(max(total, 1))")
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .allowsHitTesting(false)
}

private struct GuidedReaderPane: View {
    @StateObject private var paginationCache = ReaderPaginator()
    @ObservedObject var engine: ReaderEngine
    let style: ReaderPageStyle
    let foreground: Color
    let dimAmount: Double

    private var contentBottomPadding: CGFloat { CGFloat(style.bottomPadding) + ReaderPageLayout.footerClearance }

    var body: some View {
        GeometryReader { geometry in
            let pages = paginationCache.pages(
                for: engine,
                configuration: style.configuration(viewportSize: geometry.size)
            )
            let page = pageIndex(containing: engine.currentIndex, in: pages)

            ZStack(alignment: .bottomTrailing) {
                VStack(alignment: .leading, spacing: style.lineSpacing * 1.5) {
                    if pages.indices.contains(page) {
                        ForEach(engine.contentBlocks(in: pages[page])) { block in
                            readerBlock(block, engine: engine, style: style, imageMaxHeight: min(190, geometry.size.height * 0.32)) {
                                guidedWord(at: $0)
                            }
                        }
                    }
                }
                .padding(.horizontal, style.margin)
                .padding(.top, 16)
                .padding(.bottom, contentBottomPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id("\(engine.currentChapterRange.lowerBound)-\(page)")

                relativePageFooter(current: page + 1, total: max(pages.count, 1))
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 36).onEnded { value in
                    let horizontal = value.translation.width
                    let vertical = value.translation.height
                    guard abs(horizontal) > abs(vertical) * 1.25 else { return }
                    let targetPage = horizontal > 0 ? page - 1 : page + 1
                    guard pages.indices.contains(targetPage) else { return }
                    engine.navigate(to: pages[targetPage].lowerBound)
                }
            )
            .task(id: pages) { engine.setViewportPages(pages) }
        }
    }

    private func guidedWord(at index: Int) -> some View {
        let token = engine.tokens[index]
        let isFocused = index == engine.currentIndex
        return ReaderWordText(
            token: token,
            fontSize: style.fontSize,
            font: style.font,
            boldText: style.boldText,
            fastPrefix: style.fastPrefix,
            characterSpacing: style.characterSpacing
        )
            .foregroundStyle(isFocused ? foreground : foreground.opacity(max(0.15, 1 - dimAmount)))
            .background {
                if engine.mode == .listen && isFocused {
                    RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.25))
                }
            }
            .simultaneousGesture(LongPressGesture().onEnded { _ in
                if engine.mode == .listen { engine.listen(from: index) }
            }, including: engine.mode == .listen ? .all : .none)
            .accessibilityAction(named: Text("Listen from here")) {
                engine.listen(from: index)
            }
            .layoutValue(key: AttachesToPreviousLayoutKey.self, value: token.attachesToPrevious)
    }
}

private func pageIndex(containing wordIndex: Int, in pages: [Range<Int>]) -> Int {
    pages.firstIndex(where: { $0.contains(wordIndex) }) ?? max(pages.count - 1, 0)
}

@MainActor
@ViewBuilder
private func readerBlock<Word: View>(
    _ block: ReaderContentBlock, engine: ReaderEngine, style: ReaderPageStyle,
    imageMaxHeight: CGFloat, @ViewBuilder word: @escaping (Int) -> Word
) -> some View {
    switch block {
    case .text(_, let range):
        let indent = engine.tokens[range.lowerBound].startsParagraph ? style.fontSize * 1.5 : 0
        WordWrapLayout(
            horizontalSpacing: style.fontSize * 0.24 + style.wordSpacing,
            verticalSpacing: style.lineSpacing,
            firstLineIndent: CGFloat(indent),
            justified: style.justified
        ) {
            ForEach(range, id: \.self) { index in
                word(index).id(index)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    case .image(let image):
        InlineDocumentImageView(image: image, bookID: engine.bookID, maxHeight: imageMaxHeight)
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

private struct AttachesToPreviousLayoutKey: LayoutValueKey {
    static let defaultValue = false
}

private struct WordWrapLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat
    let firstLineIndent: CGFloat
    let justified: Bool

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        layout(subviews: subviews, proposal: proposal).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        // The reported text width can be slightly smaller than the width needed to fit
        // the same words again. Keep the line breaks used to reserve the paragraph height.
        let result = layout(subviews: subviews, proposal: proposal)
        for (index, point) in result.positions.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                anchor: .topLeading,
                proposal: .unspecified
            )
        }
    }

    private func layout(subviews: Subviews, proposal: ProposedViewSize) -> ReaderPageLayout.Lines {
        ReaderPageLayout.lines(
            items: subviews.indices.map { index in
                ReaderPageLayout.Item(
                    tokenIndex: index,
                    size: subviews[index].sizeThatFits(.unspecified),
                    attachesToPrevious: subviews[index][AttachesToPreviousLayoutKey.self]
                )
            },
            width: proposal.width ?? 320,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing,
            firstLineIndent: firstLineIndent,
            justified: justified
        )
    }
}

private struct ReaderNavigationSheet: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var engine: ReaderEngine
    @State private var tab: NavigationTab = .contents
    @State private var query = ""
    @State private var annotationExport: AnnotationBackupFile?
    @State private var exportingAnnotations = false
    @State private var restoringAnnotations = false
    @State private var annotationError: String?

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
                        Section {
                            let annotations = store.annotations(for: engine.bookID)
                            if annotations.contains(where: { $0.kind != .bookmark }) {
                                ShareLink(item: store.annotationSummary(for: engine.bookID)) {
                                    Label("Share All Highlights and Notes", systemImage: "square.and.arrow.up")
                                }
                            }
                            if !annotations.isEmpty {
                                Button {
                                    do {
                                        annotationExport = AnnotationBackupFile(data: try store.annotationBackup(for: engine.bookID))
                                        exportingAnnotations = true
                                    } catch { annotationError = error.localizedDescription }
                                } label: { Label("Save Annotation Backup", systemImage: "arrow.down.document") }
                            }
                            Button {
                                restoringAnnotations = true
                            } label: { Label("Restore Annotation Backup", systemImage: "arrow.up.document") }
                        }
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
            .fileExporter(isPresented: $exportingAnnotations, document: annotationExport,
                          contentType: .json, defaultFilename: "TempoRead-annotations") { result in
                if case .failure(let error) = result { annotationError = error.localizedDescription }
            }
            .fileImporter(isPresented: $restoringAnnotations, allowedContentTypes: [.json]) { result in
                do { try store.restoreAnnotations(from: result.get(), bookID: engine.bookID) }
                catch { annotationError = error.localizedDescription }
            }
            .alert("Annotation backup", isPresented: Binding(
                get: { annotationError != nil }, set: { if !$0 { annotationError = nil } }
            )) {
                Button("OK") { annotationError = nil }
            } message: {
                Text(annotationError ?? "")
            }
        }
    }
}

private struct AnnotationBackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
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
    let range: ClosedRange<Int>
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Selection") {
                    Text(engine.excerpt(for: range))
                }
                Section {
                    Button { save(.bookmark, range: range.lowerBound...range.lowerBound) } label: {
                        Label("Bookmark this location", systemImage: "bookmark")
                    }
                    Button { save(.highlight, range: range) } label: {
                        Label("Highlight selection", systemImage: "highlighter")
                    }
                    if range.lowerBound == range.upperBound {
                        let sentence = engine.sentenceRange(containing: range.lowerBound)
                        if sentence != range {
                            Button { save(.highlight, range: sentence) } label: {
                                Label("Highlight sentence", systemImage: "highlighter")
                            }
                        }
                    }
                }
                Section("Note") {
                    TextField("Add a thought…", text: $note, axis: .vertical)
                        .lineLimit(3...8)
                    Button("Save Note") { save(.note, range: range) }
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
