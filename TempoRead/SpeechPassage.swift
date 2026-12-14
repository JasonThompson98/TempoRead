import Foundation

/// AVSpeechSynthesizer reports UTF-16 offsets, including offsets inside a token.
struct SpeechPassage {
    let text: String
    let indices: Range<Int>
    private let starts: [Int]

    init(tokens: [ReadingToken], from start: Int, until limit: Int) {
        var text = ""
        var starts = [Int]()
        var offset = 0
        for index in start..<min(limit, start + 120) {
            let token = tokens[index]
            if index > start {
                if token.startsParagraph { break }
                if !token.attachesToPrevious {
                    text.append(" ")
                    offset += 1
                }
            }
            starts.append(offset)
            text.append(token.text)
            offset += token.text.utf16.count
            if offset >= 320, let last = token.text.last, ".!?…。！？".contains(last) { break }
            if offset >= 1200 { break }
        }
        self.text = text
        self.starts = starts
        indices = start..<(start + starts.count)
    }

    func token(at offset: Int) -> Int? {
        guard let position = starts.lastIndex(where: { $0 <= offset }), offset < text.utf16.count else { return nil }
        return indices.lowerBound + position
    }
}
