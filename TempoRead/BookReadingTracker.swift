struct BookReadingEstimate: Codable, Equatable {
    var words = 0
    var paceSamples: [Double] = []
}

struct BookReadingTracker {
    enum Viewport {
        case visible(Set<Int>, pace: Int)
        case left
    }

    private var deadlines: [Int: Double] = [:]
    private var counted: Set<Int> = []
    private var sample: (start: Double, words: Int, pace: Int)?
    private var estimate = BookReadingEstimate()
    private var pausedAt: Double?
    private var pausedSeconds = 0.0
    private(set) var visible: Set<Int> = []

    mutating func setActive(_ active: Bool, at time: Double) {
        guard active == (pausedAt != nil) else { return }
        pausedSeconds += time - (pausedAt ?? time)
        pausedAt = active ? nil : time
        sample = nil
    }

    mutating func update(_ viewport: Viewport, at time: Double) {
        let now = readingTime(at: time)
        switch viewport {
        case .left:
            collect(at: now, keeping: [])
            visible = []
            sample = nil
        case .visible(let words, let pace):
            guard words != visible else { return }
            if let sample, (3...600).contains(now - sample.start) {
                let observed = Double(sample.words) * 60 / (now - sample.start)
                if Self.plausible(observed, at: sample.pace) {
                    estimate.paceSamples = Array((estimate.paceSamples + [observed]).suffix(15))
                }
            }
            let entering = words.subtracting(visible).subtracting(counted)
            collect(at: now, keeping: words)
            let deadline = now + max(3, Double(words.count) * 20 / Double(max(1, pace)))
            for word in entering { deadlines[word] = deadline }
            sample = pausedAt == nil && words.count >= 40 && entering == words ? (now, words.count, pace) : nil
            visible = words
        }
    }

    mutating func drain(at time: Double) -> BookReadingEstimate? {
        collect(at: readingTime(at: time), keeping: visible)
        defer { estimate = BookReadingEstimate() }
        return estimate.words > 0 ? estimate : nil
    }

    private func readingTime(at time: Double) -> Double {
        (pausedAt ?? time) - pausedSeconds
    }

    private mutating func collect(at now: Double, keeping words: Set<Int>) {
        let qualified = deadlines.filter { $0.value <= now }.keys
        counted.formUnion(qualified)
        estimate.words += qualified.count
        deadlines = deadlines.filter { $0.value > now && words.contains($0.key) }
    }

    static func calibratedPace(samples: [Double], fallback: Int) -> Int {
        let sorted = samples.filter { plausible($0, at: fallback) }.sorted()
        guard sorted.count >= 5 else { return fallback }
        let median = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        return min(max(50, Int(median.rounded())), 600)
    }

    private static func plausible(_ pace: Double, at reference: Int) -> Bool {
        (0.5...1.5).contains(pace / Double(reference))
    }
}
