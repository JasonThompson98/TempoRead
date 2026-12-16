import AVFoundation
import MediaPlayer

extension AVSpeechSynthesisVoice {
    var displayLabel: String {
        let qualityLabel = quality == .premium ? " · Premium" : quality == .enhanced ? " · Enhanced" : ""
        return "\(name) · \(language)\(qualityLabel)"
    }

    static func preferredVoice(id: String, among voices: [AVSpeechSynthesisVoice]) -> AVSpeechSynthesisVoice? {
        if let selected = voices.first(where: { $0.identifier == id }) { return selected }
        let language = currentLanguageCode()
        let matches = voices.filter { $0.language == language }.sorted { $0.identifier < $1.identifier }
        return matches.first(where: { $0.quality == .premium })
            ?? matches.first(where: { $0.quality == .enhanced })
            ?? AVSpeechSynthesisVoice(language: language)
    }
}

@MainActor
final class SpeechPlayer: NSObject {
    private weak var engine: ReaderEngine?
    private let synth = AVSpeechSynthesizer()
    private let session = AVAudioSession.sharedInstance()
    private var voice: AVSpeechSynthesisVoice?
    private var queue: [(utterance: AVSpeechUtterance, passage: SpeechPassage)] = []
    private var preview: AVSpeechUtterance?
    private var commands: [(MPRemoteCommand, Any)] = []
    private var observers: [NSObjectProtocol] = []
    private var active = false
    private var startupTimeout: Task<Void, Never>?

    init(engine: ReaderEngine) {
        self.engine = engine
        super.init()
        synth.usesApplicationAudioSession = true
        synth.delegate = self
        observe(AVAudioSession.interruptionNotification, key: AVAudioSessionInterruptionTypeKey,
                value: AVAudioSession.InterruptionType.began.rawValue)
        observe(AVAudioSession.routeChangeNotification, key: AVAudioSessionRouteChangeReasonKey,
                value: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue)
    }

    private func observe(_ name: Notification.Name, key: String, value: UInt) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: .main) {
            [weak self] event in
            guard event.userInfo?[key] as? UInt == value else { return }
            MainActor.assumeIsolated {
                self?.engine?.pause()
                self?.stopPreview()
            }
        })
    }

    func start(preview sample: Bool = false) throws {
        guard let engine, let passage = engine.passage(at: engine.currentIndex) else { return }
        stopPreview()
        voice = AVSpeechSynthesisVoice.preferredVoice(id: engine.voiceID, among: AVSpeechSynthesisVoice.speechVoices())
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
        active = true
        // A missing or corrupt voice can leave the synthesizer silent with no delegate callbacks.
        startupTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            self?.engine?.pause()
            self?.stopPreview()
            self?.engine?.speechError = "Speech didn’t start. Try a different voice or check your voice downloads in Settings."
        }
        if sample {
            let utterance = makeUtterance(String(passage.text.prefix(150)))
            preview = utterance
            synth.speak(utterance)
            return
        }
        installCommands()
        nowPlaying(playing: true)
        enqueue(passage)
        if let next = engine.passage(at: passage.indices.upperBound) { enqueue(next) }
    }

    private func makeUtterance(_ text: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate,
                             max(AVSpeechUtteranceMinimumSpeechRate,
                                 AVSpeechUtteranceDefaultSpeechRate * Float(engine?.speechRate ?? 1)))
        return utterance
    }

    private func enqueue(_ passage: SpeechPassage) {
        let utterance = makeUtterance(passage.text)
        queue.append((utterance, passage))
        synth.speak(utterance)
    }

    private func finished(_ utterance: AVSpeechUtterance) {
        if utterance === preview {
            stopPreview()
            return
        }
        // Ignore late callbacks after a seek, pause, or voice change.
        guard let engine, let first = queue.first, first.utterance === utterance else { return }
        queue.removeFirst()
        let chapter = engine.currentChapter?.id
        engine.speechAdvanced(to: first.passage.indices.upperBound)
        guard engine.isPlaying else { return }
        if chapter != engine.currentChapter?.id { nowPlaying(playing: true) }
        if let last = queue.last, let next = engine.passage(at: last.passage.indices.upperBound) {
            enqueue(next)
        }
    }

    func stopPreview() {
        guard preview != nil else { return }
        stop()
    }

    func stop() {
        startupTimeout?.cancel()
        startupTimeout = nil
        preview = nil
        queue.removeAll()
        synth.stopSpeaking(at: .immediate)
        if !commands.isEmpty { nowPlaying(playing: false) }
        if active {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            active = false
        }
    }

    func close() {
        stop()
        synth.delegate = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        if !commands.isEmpty {
            for (command, target) in commands { command.removeTarget(target) }
            commands.removeAll()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
        engine = nil
    }

    private func nowPlaying(playing: Bool) {
        guard let engine else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: engine.currentChapter?.title ?? engine.narrationTitle,
            MPMediaItemPropertyArtist: engine.currentChapter == nil ? "TempoRead" : engine.narrationTitle,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? engine.speechRate : 0.0
        ]
    }

    private func installCommands() {
        guard commands.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        register(center.playCommand) { $0.play() }
        register(center.pauseCommand) { $0.pause() }
        register(center.togglePlayPauseCommand) { $0.togglePlayback() }
        register(center.previousTrackCommand) { $0.skipSentence(forward: false) }
        register(center.nextTrackCommand) { $0.skipSentence(forward: true) }
    }

    private func register(_ command: MPRemoteCommand, action: @escaping @MainActor (ReaderEngine) -> Void) {
        let target = command.addTarget { [weak self] _ in
            DispatchQueue.main.async {
                guard let engine = self?.engine, engine.mode == .listen else { return }
                action(engine)
            }
            return .success
        }
        commands.append((command, target))
    }
}

extension SpeechPlayer: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard utterance === self?.preview || utterance === self?.queue.first?.utterance else { return }
            self?.startupTimeout?.cancel()
            guard let first = self?.queue.first, first.utterance === utterance else { return }
            self?.engine?.speechAdvanced(to: first.passage.indices.lowerBound)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                      willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let first = self?.queue.first, first.utterance === utterance,
                  let index = first.passage.token(at: range.location) else { return }
            self?.engine?.speechAdvanced(to: index)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in self?.finished(utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if utterance === self.preview { self.stopPreview() }
            else if utterance === self.queue.first?.utterance { self.engine?.pause() }
        }
    }
}
