import AVFoundation
import SwiftUI

extension ReaderEngine {
    var rateLabel: String { Self.rateLabel(speechRate) }

    static func rateLabel(_ rate: Double) -> String {
        rate.formatted(.number.precision(.fractionLength(0...2))) + "×"
    }
}

struct ListenSettings: View {
    @ObservedObject var engine: ReaderEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var voices: [AVSpeechSynthesisVoice] = []

    private var selectedVoice: String {
        voices.contains(where: { $0.identifier == engine.voiceID }) ? engine.voiceID : ""
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Voice", selection: Binding(
                        get: { selectedVoice },
                        set: { engine.configureSpeech(voice: $0, rate: engine.speechRate) }
                    )) {
                        Text("Automatic").tag("")
                        ForEach(voices, id: \.identifier) { voice in
                            Text(voice.displayLabel).tag(voice.identifier)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    if selectedVoice.isEmpty,
                       let voice = AVSpeechSynthesisVoice.preferredVoice(id: "", among: voices) {
                        Text("Using \(voice.displayLabel)").font(.footnote).foregroundStyle(.secondary)
                    }
                    Button { engine.previewVoice() } label: {
                        Label("Preview from current word", systemImage: "speaker.wave.2")
                    }
                    if let error = engine.speechError { Text(error).foregroundStyle(.red) }
                } header: {
                    Text("Narration")
                } footer: {
                    Text("Preview pauses playback. Automatic prefers a Premium or Enhanced voice in your device’s speech language. Download more voices in Settings → Accessibility → Read & Speak.")
                }

                Section {
                    Picker("Speech rate", selection: Binding(
                        get: { engine.speechRate },
                        set: { engine.configureSpeech(voice: engine.voiceID, rate: $0) }
                    )) {
                        ForEach([0.6, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2], id: \.self) { rate in
                            Text(ReaderEngine.rateLabel(rate)).tag(rate)
                        }
                    }
                } footer: {
                    Text("Relative to the voice’s default rate. Actual speaking speed varies by voice.")
                }

                Section("Sleep timer") {
                    Menu {
                        ForEach([5, 10, 15, 30, 45, 60], id: \.self) { minutes in
                            Button("\(minutes) minutes") { engine.setSleepTimer(minutes: minutes) }
                        }
                    } label: {
                        LabeledContent("Pause at", value: engine.sleepDeadline?.formatted(date: .omitted, time: .shortened) ?? "Off")
                    }
                    if engine.sleepDeadline != nil {
                        Button("Cancel timer") { engine.setSleepTimer(minutes: nil) }
                    }
                }
            }
            .navigationTitle("Listen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .onChange(of: phase, initial: true) { _, phase in
            guard phase == .active else { return }
            voices = AVSpeechSynthesisVoice.speechVoices().sorted {
                ($0.language, $0.name) < ($1.language, $1.name)
            }
        }
        .onDisappear { engine.stopPreview() }
    }
}
