import XCTest
import CoreGraphics
@testable import TempoRead

final class ReaderPageLayoutTests: XCTestCase {
    func testLineLayoutUsesAvailableWidthAndExactVerticalCapacity() {
        let items = (0..<10).map {
            ReaderPageLayout.Item(
                tokenIndex: $0,
                size: CGSize(width: 40, height: 20),
                attachesToPrevious: false
            )
        }

        let result = ReaderPageLayout.lines(
            items: items,
            width: 90,
            horizontalSpacing: 10,
            verticalSpacing: 5,
            firstLineIndent: 0,
            justified: false
        )

        XCTAssertEqual(result.lines.count, 5)
        XCTAssertEqual(result.size.height, 120)
        XCTAssertEqual(result.positions[2], CGPoint(x: 0, y: 25))
    }

    func testBottomPaddingRepaginatesWithoutLosingTokens() {
        let tokens = (0..<120).map { index in
            ReadingToken(
                text: "word\(index)",
                isEmphasized: false,
                isItalic: false,
                startsParagraph: index == 0
            )
        }
        let blocks: [ReaderContentBlock] = [.text(id: "body", range: 0..<tokens.count)]
        let roomy = configuration(bottomPadding: 0)
        let padded = configuration(bottomPadding: 100)

        let roomyPages = ReaderPageLayout.pages(
            tokens: tokens,
            blocks: blocks,
            chapterStarts: [],
            requestedRange: 0..<tokens.count,
            configuration: roomy
        )
        let paddedPages = ReaderPageLayout.pages(
            tokens: tokens,
            blocks: blocks,
            chapterStarts: [],
            requestedRange: 0..<tokens.count,
            configuration: padded
        )

        XCTAssertGreaterThan(paddedPages.count, roomyPages.count)
        XCTAssertEqual(roomyPages.first?.lowerBound, 0)
        XCTAssertEqual(roomyPages.last?.upperBound, tokens.count)
        XCTAssertEqual(paddedPages.first?.lowerBound, 0)
        XCTAssertEqual(paddedPages.last?.upperBound, tokens.count)
        XCTAssertTrue(zip(roomyPages, roomyPages.dropFirst()).allSatisfy { pair in
            pair.0.upperBound == pair.1.lowerBound
        })
        XCTAssertTrue(zip(paddedPages, paddedPages.dropFirst()).allSatisfy { pair in
            pair.0.upperBound == pair.1.lowerBound
        })
    }

    func testRenderedAndPaginatedWordWidthsShareOneMetric() {
        let token = ReadingToken(
            text: "Wasteland",
            isEmphasized: true,
            isItalic: true,
            startsParagraph: false
        )
        let glyph = ReaderTextMetrics.glyphSize(
            for: token,
            fontSize: 24,
            font: .serif,
            boldText: false,
            fastPrefix: true,
            characterSpacing: 0.5
        )
        let layout = ReaderTextMetrics.layoutSize(
            for: token,
            fontSize: 24,
            font: .serif,
            boldText: false,
            fastPrefix: true,
            characterSpacing: 0.5
        )

        XCTAssertEqual(layout.width, glyph.width)
        XCTAssertEqual(layout.height, glyph.height + ReaderTextMetrics.verticalPadding * 2)
    }

    func testInlineImageCapacityParticipatesInPageFitting() {
        let tokens = (0..<80).map { index in
            ReadingToken(
                text: "word\(index)",
                isEmphasized: false,
                isItalic: false,
                startsParagraph: index == 0
            )
        }
        let image = DocumentImage(
            id: UUID(),
            assetFileName: "figure.png",
            altText: "A two-line figure caption",
            anchorWordIndex: 0
        )
        let text = ReaderContentBlock.text(id: "body", range: 0..<tokens.count)
        let withoutImage = ReaderPageLayout.pages(
            tokens: tokens,
            blocks: [text],
            chapterStarts: [],
            requestedRange: 0..<tokens.count,
            configuration: configuration(bottomPadding: 0)
        )
        let withImage = ReaderPageLayout.pages(
            tokens: tokens,
            blocks: [.image(image), text],
            chapterStarts: [],
            requestedRange: 0..<tokens.count,
            configuration: configuration(bottomPadding: 0)
        )

        XCTAssertGreaterThanOrEqual(withImage.count, withoutImage.count)
        XCTAssertEqual(withImage.first?.lowerBound, 0)
        XCTAssertEqual(withImage.last?.upperBound, tokens.count)
    }

    private func configuration(bottomPadding: CGFloat) -> ReaderPageLayout.Configuration {
        ReaderPageStyle(
            fontSize: 18,
            font: .serif,
            boldText: false,
            margin: 20,
            bottomPadding: bottomPadding,
            lineSpacing: 6,
            characterSpacing: 0,
            wordSpacing: 2,
            justified: false,
            fastPrefix: false
        ).configuration(viewportSize: CGSize(width: 260, height: 220))
    }
}
