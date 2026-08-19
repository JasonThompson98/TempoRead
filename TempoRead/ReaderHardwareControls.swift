import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

/// Converts hardware volume-button changes into reader pace increments while
/// restoring the user's original system volume when the reader closes.
struct HardwareVolumeWPMControl: UIViewControllerRepresentable {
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

final class HardwareVolumeObserverController: UIViewController {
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
        try? audioSession.setActive(true)
        originalVolume = audioSession.outputVolume
        observation = audioSession.observe(\.outputVolume, options: [.old, .new]) { [weak self] _, change in
            guard let self,
                  let oldValue = change.oldValue,
                  let newValue = change.newValue,
                  abs(newValue - oldValue) > 0.001 else { return }
            DispatchQueue.main.async {
                guard !self.isRecentring else { return }
                self.onChange(newValue > oldValue ? 10 : -10)
                self.recentreVolume()
            }
        }
        DispatchQueue.main.async { [weak self] in self?.recentreVolume() }
    }

    private func recentreVolume() {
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
