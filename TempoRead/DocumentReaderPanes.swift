import SwiftUI
import UIKit

struct BookReaderPane: View {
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
                LazyVStack(alignment: .leading, spacing: lineSpacing * 1.5) {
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
                    LazyVStack(alignment: .leading, spacing: lineSpacing * 1.5) {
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
        .tabViewStyle(.page(indexDisplayMode: engine.showControls ? .automatic : .never))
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
            .padding(.vertical, 1)
            .background(annotationColor(at: index, annotations: annotations))
            .onTapGesture { engine.navigate(to: index) }
            .onLongPressGesture { annotationIndex = index }
            .layoutValue(key: AttachesToPreviousLayoutKey.self, value: token.attachesToPrevious)
    }

    private func annotationColor(at index: Int, annotations: [ReadingAnnotation]) -> Color {
        annotations.contains { $0.kind != .bookmark && ($0.startWordIndex...$0.endWordIndex).contains(index) }
            ? Color.yellow.opacity(0.28) : Color.clear
    }
}

struct GuidedReaderPane: View {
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
                fastPrefix: fastPrefix
            )
            let page = pageIndex(containing: engine.currentIndex, in: pages)

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: lineSpacing * 1.5) {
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

                if engine.showControls {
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
            }
            .contentShape(Rectangle())
            .onTapGesture { engine.togglePlayback() }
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
            .foregroundStyle(isFocused ? Color.black : Color.black.opacity(max(0.15, 1 - dimAmount)))
            .padding(.vertical, 1)
            .layoutValue(key: AttachesToPreviousLayoutKey.self, value: token.attachesToPrevious)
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
        let emphasizedFont = font.uiFont(size: fontSize, weight: .bold)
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
            let leadingSpace = token.attachesToPrevious ? 0 : spaceWidth
            if lineWidth > 0,
               lineWidth + leadingSpace + wordWidth > availableWidth,
               !token.attachesToPrevious {
                line += 1
                lineWidth = 0
            }
            if line > maxLines, index > pageStart {
                pages.append(pageStart..<index)
                pageStart = index
                line = 1
                lineWidth = 0
            }
            lineWidth += (lineWidth > 0 ? leadingSpace : 0) + wordWidth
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

private struct AttachesToPreviousLayoutKey: LayoutValueKey {
    static let defaultValue = false
}

private struct WordWrapLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat
    let justified: Bool

    private struct Line {
        var indices: [Int]
        var sizes: [CGSize]
        var spacingsBefore: [CGFloat]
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
        var current = Line(indices: [], sizes: [], spacingsBefore: [], naturalWidth: 0, height: 0)
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let attachesToPrevious = subview[AttachesToPreviousLayoutKey.self]
            var spacingBefore = current.indices.isEmpty || attachesToPrevious ? 0 : horizontalSpacing
            let proposedWidth = current.naturalWidth + spacingBefore + size.width
            if !current.indices.isEmpty, proposedWidth > width, !attachesToPrevious {
                lines.append(current)
                current = Line(indices: [], sizes: [], spacingsBefore: [], naturalWidth: 0, height: 0)
                spacingBefore = 0
            }
            current.naturalWidth += spacingBefore + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
            current.sizes.append(size)
            current.spacingsBefore.append(spacingBefore)
        }
        if !current.indices.isEmpty { lines.append(current) }

        var positions = Array(repeating: CGPoint.zero, count: subviews.count)
        var y: CGFloat = 0
        var usedWidth: CGFloat = 0
        for (lineIndex, line) in lines.enumerated() {
            let canJustify = justified
                && lineIndex < lines.count - 1
                && width.isFinite
            let expandableGaps = line.spacingsBefore.dropFirst().filter { $0 > 0 }.count
            let justificationExtra = canJustify && expandableGaps > 0
                ? max(0, width - line.naturalWidth) / CGFloat(expandableGaps)
                : 0
            var x: CGFloat = 0
            for offset in line.indices.indices {
                if offset > 0 {
                    let baseSpacing = line.spacingsBefore[offset]
                    x += baseSpacing + (baseSpacing > 0 ? justificationExtra : 0)
                }
                positions[line.indices[offset]] = CGPoint(x: x, y: y)
                x += line.sizes[offset].width
            }
            usedWidth = max(usedWidth, x)
            y += line.height
            if lineIndex < lines.count - 1 { y += verticalSpacing }
        }

        return (CGSize(width: min(usedWidth, width), height: y), positions)
    }
}

