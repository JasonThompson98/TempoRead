import SwiftUI
import UIKit

struct ReaderPageStyle: Hashable {
    let fontSize: Double
    let font: ReaderFont
    let boldText: Bool
    let margin: Double
    let bottomPadding: Double
    let lineSpacing: Double
    let characterSpacing: Double
    let wordSpacing: Double
    let justified: Bool
    let fastPrefix: Bool

    func configuration(viewportSize: CGSize) -> ReaderPageLayout.Configuration {
        ReaderPageLayout.Configuration(
            viewportWidth: viewportSize.width,
            viewportHeight: viewportSize.height,
            fontSize: fontSize,
            fontName: font.rawValue,
            boldText: boldText,
            horizontalMargin: margin,
            topPadding: 16,
            bottomPadding: bottomPadding + ReaderPageLayout.footerClearance,
            lineSpacing: lineSpacing,
            characterSpacing: characterSpacing,
            wordSpacing: wordSpacing,
            justified: justified,
            fastPrefix: fastPrefix,
            imageMaxHeight: min(190, viewportSize.height * 0.32)
        )
    }
}

/// The single layout seam for reading text. Pagination and on-screen placement both
/// consume this module so a typography or spacing change cannot make them disagree.
enum ReaderPageLayout {
    /// Space occupied by the persistent relative-page footer overlay.
    static let footerClearance: CGFloat = 28

    struct Configuration: Hashable {
        let viewportWidth: CGFloat
        let viewportHeight: CGFloat
        let fontSize: CGFloat
        let fontName: String
        let boldText: Bool
        let horizontalMargin: CGFloat
        let topPadding: CGFloat
        let bottomPadding: CGFloat
        let lineSpacing: CGFloat
        let characterSpacing: CGFloat
        let wordSpacing: CGFloat
        let justified: Bool
        let fastPrefix: Bool
        let imageMaxHeight: CGFloat

        var font: ReaderFont { ReaderFont(rawValue: fontName) ?? .fast }
        var contentWidth: CGFloat { max(1, viewportWidth - horizontalMargin * 2) }
        var contentHeight: CGFloat { max(1, viewportHeight - topPadding - bottomPadding) }
        var horizontalSpacing: CGFloat { fontSize * 0.24 + wordSpacing }
        var paragraphSpacing: CGFloat { lineSpacing * 1.5 }
    }

    struct Item {
        let tokenIndex: Int
        let size: CGSize
        let attachesToPrevious: Bool
    }

    struct Line {
        let itemOffsets: [Int]
        let height: CGFloat
    }

    struct Lines {
        let size: CGSize
        let positions: [CGPoint]
        let lines: [Line]
    }

    static func lines(
        items: [Item],
        width: CGFloat,
        horizontalSpacing: CGFloat,
        verticalSpacing: CGFloat,
        firstLineIndent: CGFloat,
        justified: Bool
    ) -> Lines {
        guard !items.isEmpty else {
            return Lines(size: .zero, positions: [], lines: [])
        }

        struct PendingLine {
            var offsets: [Int]
            var spacingsBefore: [CGFloat]
            var naturalWidth: CGFloat
            var height: CGFloat
            var leadingIndent: CGFloat
        }

        let availableWidth = max(1, width)
        var pending: [PendingLine] = []
        var current = PendingLine(
            offsets: [],
            spacingsBefore: [],
            naturalWidth: min(firstLineIndent, availableWidth * 0.3),
            height: 0,
            leadingIndent: min(firstLineIndent, availableWidth * 0.3)
        )

        for offset in items.indices {
            let item = items[offset]
            var spacingBefore = current.offsets.isEmpty || item.attachesToPrevious ? 0 : horizontalSpacing
            let proposedWidth = current.naturalWidth + spacingBefore + item.size.width
            if !current.offsets.isEmpty,
               proposedWidth > availableWidth,
               !item.attachesToPrevious {
                pending.append(current)
                current = PendingLine(
                    offsets: [], spacingsBefore: [], naturalWidth: 0, height: 0, leadingIndent: 0
                )
                spacingBefore = 0
            }
            current.naturalWidth += spacingBefore + item.size.width
            current.height = max(current.height, item.size.height)
            current.offsets.append(offset)
            current.spacingsBefore.append(spacingBefore)
        }
        if !current.offsets.isEmpty { pending.append(current) }

        var positions = Array(repeating: CGPoint.zero, count: items.count)
        var resultLines: [Line] = []
        var y: CGFloat = 0
        var usedWidth: CGFloat = 0
        for (lineIndex, line) in pending.enumerated() {
            let expandableGaps = line.spacingsBefore.dropFirst().filter { $0 > 0 }.count
            let canJustify = justified && lineIndex < pending.count - 1 && expandableGaps > 0
            let extra = canJustify
                ? max(0, availableWidth - line.naturalWidth) / CGFloat(expandableGaps)
                : 0
            var x = line.leadingIndent
            for itemOffset in line.offsets.indices {
                if itemOffset > 0 {
                    let base = line.spacingsBefore[itemOffset]
                    x += base + (base > 0 ? extra : 0)
                }
                let offset = line.offsets[itemOffset]
                positions[offset] = CGPoint(x: x, y: y)
                x += items[offset].size.width
            }
            usedWidth = max(usedWidth, x)
            resultLines.append(Line(itemOffsets: line.offsets, height: line.height))
            y += line.height
            if lineIndex < pending.count - 1 { y += verticalSpacing }
        }

        return Lines(
            size: CGSize(width: min(usedWidth, availableWidth), height: y),
            positions: positions,
            lines: resultLines
        )
    }

    static func pages(
        tokens: [ReadingToken],
        blocks: [ReaderContentBlock],
        chapterStarts: Set<Int>,
        requestedRange: Range<Int>,
        configuration: Configuration
    ) -> [Range<Int>] {
        struct Row {
            let range: Range<Int>
            let contentHeight: CGFloat
            let spacingBefore: CGFloat
        }

        guard !requestedRange.isEmpty else { return [] }
        var rows: [Row] = []
        var hasPreviousBlock = false
        var pendingImageHeight: CGFloat = 0
        var pendingExternalSpacing: CGFloat = 0

        for block in blocks {
            switch block {
            case .image(let image):
                if pendingImageHeight == 0 {
                    pendingExternalSpacing = hasPreviousBlock ? configuration.paragraphSpacing : 0
                } else {
                    pendingImageHeight += configuration.paragraphSpacing
                }
                let captionHeight = image.altText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                    ? configuration.font.uiFont(size: 12, weight: .regular).lineHeight * 2 + 6
                    : 0
                pendingImageHeight += configuration.imageMaxHeight + captionHeight
                hasPreviousBlock = true

            case .text(_, let range):
                let items = range.map { index in
                    Item(
                        tokenIndex: index,
                        size: ReaderTextMetrics.layoutSize(
                            for: tokens[index],
                            fontSize: configuration.fontSize,
                            font: configuration.font,
                            boldText: configuration.boldText,
                            fastPrefix: configuration.fastPrefix,
                            characterSpacing: configuration.characterSpacing
                        ),
                        attachesToPrevious: tokens[index].attachesToPrevious
                    )
                }
                let result = lines(
                    items: items,
                    width: configuration.contentWidth,
                    horizontalSpacing: configuration.horizontalSpacing,
                    verticalSpacing: configuration.lineSpacing,
                    firstLineIndent: tokens[range.lowerBound].startsParagraph
                        ? configuration.fontSize * 1.5
                        : 0,
                    justified: configuration.justified
                )

                for (lineIndex, line) in result.lines.enumerated() {
                    guard let firstOffset = line.itemOffsets.first,
                          let lastOffset = line.itemOffsets.last else { continue }
                    let lowerBound = items[firstOffset].tokenIndex
                    let upperBound = items[lastOffset].tokenIndex + 1
                    let firstLine = lineIndex == 0
                    let imageAndCaption = firstLine ? pendingImageHeight : 0
                    let imageToTextSpacing = firstLine && pendingImageHeight > 0
                        ? configuration.paragraphSpacing
                        : 0
                    let spacingBefore: CGFloat
                    if firstLine, pendingImageHeight > 0 {
                        spacingBefore = pendingExternalSpacing
                    } else if firstLine {
                        spacingBefore = hasPreviousBlock ? configuration.paragraphSpacing : 0
                    } else {
                        spacingBefore = configuration.lineSpacing
                    }
                    rows.append(Row(
                        range: lowerBound..<upperBound,
                        contentHeight: imageAndCaption + imageToTextSpacing + line.height,
                        spacingBefore: spacingBefore
                    ))
                    if firstLine {
                        pendingImageHeight = 0
                        pendingExternalSpacing = 0
                    }
                }
                hasPreviousBlock = true
            }
        }

        guard !rows.isEmpty else { return [requestedRange] }
        var pages: [Range<Int>] = []
        var pageLowerBound: Int?
        var pageUpperBound = requestedRange.lowerBound
        var usedHeight: CGFloat = 0

        func finishPage() {
            guard let lower = pageLowerBound, lower < pageUpperBound else { return }
            pages.append(lower..<pageUpperBound)
        }

        for row in rows {
            let startsChapter = chapterStarts.contains(row.range.lowerBound)
            if startsChapter, pageLowerBound != nil {
                finishPage()
                pageLowerBound = nil
                usedHeight = 0
            }

            let spacing = pageLowerBound == nil ? 0 : row.spacingBefore
            let requiredHeight = spacing + row.contentHeight
            if pageLowerBound != nil,
               usedHeight + requiredHeight > configuration.contentHeight {
                finishPage()
                pageLowerBound = nil
                usedHeight = 0
            }
            pageLowerBound = pageLowerBound ?? row.range.lowerBound
            pageUpperBound = max(pageUpperBound, row.range.upperBound)
            usedHeight += (usedHeight == 0 ? 0 : row.spacingBefore) + row.contentHeight
        }
        finishPage()
        return pages.isEmpty ? [requestedRange] : pages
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

enum ReaderTextMetrics {
    static let verticalPadding: CGFloat = 1

    static func glyphSize(
        for token: ReadingToken,
        fontSize: CGFloat,
        font: ReaderFont,
        boldText: Bool,
        fastPrefix: Bool,
        characterSpacing: CGFloat
    ) -> CGSize {
        let weight: UIFont.Weight = token.isEmphasized ? .bold : (boldText ? .semibold : .regular)
        let attributed = NSMutableAttributedString(
            string: token.text,
            attributes: [
                .font: font.uiFont(size: fontSize, weight: weight, italic: token.italicized),
                .kern: characterSpacing
            ]
        )
        if fastPrefix, attributed.length > 0 {
            let prefixLength = (String(token.text.prefix(2)) as NSString).length
            attributed.addAttribute(
                .font,
                value: font.uiFont(size: fontSize, weight: .bold, italic: token.italicized),
                range: NSRange(location: 0, length: prefixLength)
            )
        }
        let bounds = attributed.boundingRect(
            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        return CGSize(width: max(1, ceil(bounds.width)), height: max(1, ceil(bounds.height)))
    }

    static func layoutSize(
        for token: ReadingToken,
        fontSize: CGFloat,
        font: ReaderFont,
        boldText: Bool,
        fastPrefix: Bool,
        characterSpacing: CGFloat
    ) -> CGSize {
        let glyph = glyphSize(
            for: token,
            fontSize: fontSize,
            font: font,
            boldText: boldText,
            fastPrefix: fastPrefix,
            characterSpacing: characterSpacing
        )
        return CGSize(width: glyph.width, height: glyph.height + verticalPadding * 2)
    }
}

@MainActor
final class ReaderPaginator: ObservableObject {
    private struct Key: Hashable {
        let range: Range<Int>
        let configuration: ReaderPageLayout.Configuration
    }

    private var cachedPages: [Key: [Range<Int>]] = [:]

    func pages(
        for engine: ReaderEngine,
        range requestedRange: Range<Int>? = nil,
        configuration: ReaderPageLayout.Configuration
    ) -> [Range<Int>] {
        let range = requestedRange ?? engine.currentChapterRange
        guard !range.isEmpty else { return [] }
        let key = Key(range: range, configuration: configuration)
        if let cached = cachedPages[key] { return cached }
        if cachedPages.count >= 24 { cachedPages.removeAll(keepingCapacity: true) }

        let pages = ReaderPageLayout.pages(
            tokens: engine.tokens,
            blocks: engine.contentBlocks(in: range),
            chapterStarts: Set(engine.chapters.map(\.startWordIndex)),
            requestedRange: range,
            configuration: configuration
        )
        cachedPages[key] = pages
        return pages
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
        if self == .monospaced {
            return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        }
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        let systemDesign: UIFontDescriptor.SystemDesign = self == .rounded ? .rounded : .serif
        guard let descriptor = base.fontDescriptor.withDesign(systemDesign) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    func uiFont(size: CGFloat, weight: UIFont.Weight, italic: Bool) -> UIFont {
        let base = uiFont(size: size, weight: weight)
        guard italic,
              let descriptor = base.fontDescriptor.withSymbolicTraits(
                base.fontDescriptor.symbolicTraits.union(.traitItalic)
              ) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }
}
