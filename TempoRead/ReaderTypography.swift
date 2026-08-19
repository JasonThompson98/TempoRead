import SwiftUI
import UIKit

struct ORPWord: View {
    let word: String
    let font: Font
    let characterSpacing: CGFloat
    let fastPrefix: Bool
    let italic: Bool

    private var pivot: Int {
        let chars = Array(word)
        guard !chars.isEmpty else { return 0 }
        switch chars.count {
        case 0...1: return 0
        case 2...5: return 1
        case 6...9: return 2
        case 10...13: return 3
        default: return min(4, chars.count - 1)
        }
    }

    var body: some View {
        let characters = Array(word)
        HStack(spacing: characterSpacing) {
            ForEach(characters.indices, id: \.self) { index in
                character(characters[index], at: index)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.45)
        .accessibilityLabel(word)
    }

    private func character(_ character: Character, at index: Int) -> Text {
        var text = Text(String(character))
            .font(font.weight(fastPrefix && index < 2 ? .bold : (fastPrefix ? .regular : .semibold)))
        if italic { text = text.italic() }
        if index == pivot { text = text.foregroundColor(.accentColor) }
        return text
    }
}

struct ReaderWordText: View {
    let token: ReadingToken
    let fontSize: Double
    let font: ReaderFont
    let boldText: Bool
    let fastPrefix: Bool
    let characterSpacing: Double

    var body: some View {
        Text(ReaderTextStyler.word(token, fontSize: fontSize, font: font, boldText: boldText, fastPrefix: fastPrefix))
            .tracking(characterSpacing)
    }
}

struct ReaderPhraseText: View {
    let tokens: [ReadingToken]
    let fontSize: Double
    let font: ReaderFont
    let characterSpacing: Double
    let fastPrefix: Bool

    var body: some View {
        Text(ReaderTextStyler.phrase(tokens, fontSize: fontSize, font: font, fastPrefix: fastPrefix))
            .tracking(characterSpacing)
    }
}

enum ReaderTextStyler {
    static func word(
        _ token: ReadingToken,
        fontSize: Double,
        font: ReaderFont,
        boldText: Bool,
        fastPrefix: Bool
    ) -> AttributedString {
        var result = AttributedString(token.text)
        let baseWeight: Font.Weight = token.isEmphasized ? .bold : (boldText ? .semibold : .regular)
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
            if index > 0, !token.attachesToPrevious { result.append(AttributedString(" ")) }
            result.append(word(token, fontSize: fontSize, font: font, boldText: true, fastPrefix: fastPrefix))
        }
        return result
    }
}

extension ReaderFont {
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
            let name: String
            if weight.rawValue >= UIFont.Weight.bold.rawValue { name = "AvenirNext-Bold" }
            else if weight.rawValue >= UIFont.Weight.semibold.rawValue { name = "AvenirNext-DemiBold" }
            else { name = "AvenirNext-Medium" }
            return UIFont(name: name, size: size) ?? UIFont.systemFont(ofSize: size, weight: weight)
        }
        if self == .monospaced { return UIFont.monospacedSystemFont(ofSize: size, weight: weight) }
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        let systemDesign: UIFontDescriptor.SystemDesign = self == .rounded ? .rounded : .serif
        guard let descriptor = base.fontDescriptor.withDesign(systemDesign) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }
}
