import Foundation
import PDFKit
import UIKit
import ZIPFoundation

struct DocumentParser {
    static func parse(url: URL, format: BookFormat) throws -> ParsedDocument {
        switch format {
        case .pdf: return try PDFImporter.parse(url: url)
        case .epub: return try EPUBImporter.parse(url: url)
        case .mobi: return try MOBIImporter.parse(url: url)
        }
    }
}

struct RichHTMLContent {
    struct ImageReference {
        var source: String
        var altText: String?
        var anchorWordIndex: Int
    }

    var text: String
    var images: [ImageReference]
    var tokens: [ReadingToken]
}

struct PDFImporter {
    static func parse(url: URL) throws -> ParsedDocument {
        guard let document = PDFDocument(url: url) else { throw ReaderError.unreadablePDF }
        var chunks: [String] = []
        var tokens: [ReadingToken] = []
        var chapters: [ParsedChapter] = []
        var wordOffset = 0
        for pageIndex in 0..<document.pageCount {
            guard let pageText = document.page(at: pageIndex)?.string, !pageText.isEmpty else { continue }
            chapters.append(ParsedChapter(title: "Page \(pageIndex + 1)", startWordIndex: wordOffset))
            chunks.append(pageText)
            let pageTokens = TextTools.readingTokens(from: pageText)
            tokens.append(contentsOf: pageTokens)
            wordOffset += pageTokens.count
        }
        let text = chunks.joined(separator: "\n\n")
        guard !tokens.isEmpty else { throw ReaderError.unreadablePDF }
        let title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
        let author = document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String
        let coverData = document.page(at: 0)?
            .thumbnail(of: CGSize(width: 480, height: 720), for: .mediaBox)
            .jpegData(compressionQuality: 0.86)
        return ParsedDocument(
            title: title?.isEmpty == false ? title! : url.deletingPathExtension().lastPathComponent,
            author: author,
            text: text,
            pageCount: document.pageCount,
            chapters: chapters,
            coverData: coverData,
            tokens: tokens
        )
    }
}

struct EPUBImporter {
    static func parse(url: URL) throws -> ParsedDocument {
        let archive = try Archive(url: url, accessMode: .read)
        guard let containerData = try read(path: "META-INF/container.xml", archive: archive) else {
            throw ReaderError.invalidEPUB
        }

        let containerParser = ContainerXMLParser()
        guard let opfPath = containerParser.parse(data: containerData) else { throw ReaderError.invalidEPUB }
        guard let opfData = try read(path: opfPath, archive: archive) else { throw ReaderError.invalidEPUB }

        let packageParser = PackageXMLParser()
        let package = packageParser.parse(data: opfData)
        let basePath = (opfPath as NSString).deletingLastPathComponent

        var chunks: [String] = []
        var tokens: [ReadingToken] = []
        var chapters: [ParsedChapter] = []
        var images: [ParsedImage] = []
        var wordOffset = 0
        let spinePaths = package.spine.compactMap { id in
            package.manifest[id].map { join(basePath: basePath, relative: $0) }
        }

        let candidates: [String]
        if spinePaths.isEmpty {
            candidates = archive.map(\.path).filter {
                let lower = $0.lowercased()
                return lower.hasSuffix(".xhtml") || lower.hasSuffix(".html") || lower.hasSuffix(".htm")
            }.sorted()
        } else {
            candidates = spinePaths
        }

        for path in candidates {
            if let data = try read(path: path, archive: archive),
               let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                let richContent = TextTools.htmlToRichText(html)
                let text = richContent.text
                if !text.isEmpty {
                    let title = TextTools.firstHeading(from: html)
                        ?? "Chapter \(chapters.count + 1)"
                    chapters.append(ParsedChapter(title: title, startWordIndex: wordOffset))
                    chunks.append(text)
                    tokens.append(contentsOf: richContent.tokens)
                }
                let chapterBasePath = (path as NSString).deletingLastPathComponent
                for reference in richContent.images {
                    let imageData: Data?
                    if reference.source.lowercased().hasPrefix("data:image/") {
                        imageData = Self.dataImage(from: reference.source)
                    } else {
                        let imagePath = join(basePath: chapterBasePath, relative: reference.source)
                        imageData = try read(path: imagePath, archive: archive)
                    }
                    if let imageData {
                        images.append(ParsedImage(
                            data: imageData,
                            altText: reference.altText,
                            anchorWordIndex: wordOffset + reference.anchorWordIndex
                        ))
                    }
                }
                wordOffset += richContent.tokens.count
            }
        }

        let text = chunks.joined(separator: "\n\n")
        guard !tokens.isEmpty else { throw ReaderError.emptyDocument }
        let declaredCoverPath = package.coverHref.map { join(basePath: basePath, relative: $0) }
        let coverPath = declaredCoverPath ?? archive.map(\.path).first { path in
            let lower = path.lowercased()
            return lower.contains("cover")
                && (lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".png") || lower.hasSuffix(".webp"))
        }
        let coverData: Data?
        if let coverPath {
            coverData = try read(path: coverPath, archive: archive)
        } else {
            coverData = nil
        }
        return ParsedDocument(
            title: package.title ?? url.deletingPathExtension().lastPathComponent,
            author: package.author,
            text: text,
            pageCount: nil,
            chapters: chapters,
            coverData: coverData,
            images: images,
            tokens: tokens
        )
    }

    private static func read(path: String, archive: Archive) throws -> Data? {
        guard let entry = archive[path] else { return nil }
        var output = Data()
        _ = try archive.extract(entry, consumer: { output.append($0) })
        return output
    }

    private static func join(basePath: String, relative: String) -> String {
        let cleanRelative = relative.components(separatedBy: "#").first?.components(separatedBy: "?").first ?? relative
        let decoded = cleanRelative.removingPercentEncoding ?? cleanRelative
        if basePath.isEmpty { return decoded }
        let raw = (basePath as NSString).appendingPathComponent(decoded)
        let components = raw.split(separator: "/")
        var stack: [Substring] = []
        for component in components {
            if component == "." { continue }
            if component == ".." { if !stack.isEmpty { stack.removeLast() }; continue }
            stack.append(component)
        }
        return stack.joined(separator: "/")
    }

    private static func dataImage(from source: String) -> Data? {
        guard let comma = source.firstIndex(of: ",") else { return nil }
        let metadata = source[..<comma].lowercased()
        let payload = String(source[source.index(after: comma)...])
        if metadata.contains(";base64") { return Data(base64Encoded: payload) }
        return payload.removingPercentEncoding?.data(using: .utf8)
    }
}

private final class ContainerXMLParser: NSObject, XMLParserDelegate {
    private var rootfile: String?

    func parse(data: Data) -> String? {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return rootfile
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        if elementName.lowercased().hasSuffix("rootfile"), let value = attributeDict["full-path"] {
            rootfile = value
        }
    }
}

private struct EPUBPackage {
    var title: String?
    var author: String?
    var manifest: [String: String] = [:]
    var spine: [String] = []
    var coverID: String?
    var coverHref: String?
}

private final class PackageXMLParser: NSObject, XMLParserDelegate {
    private var result = EPUBPackage()
    private var currentTextElement: String?
    private var buffer = ""

    func parse(data: Data) -> EPUBPackage {
        result = EPUBPackage()
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return result
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let lower = elementName.lowercased()
        if lower.hasSuffix("title") || lower.hasSuffix("creator") {
            currentTextElement = lower
            buffer = ""
        } else if lower.hasSuffix("item"), let id = attributeDict["id"], let href = attributeDict["href"] {
            result.manifest[id] = href
            if attributeDict["properties"]?.split(separator: " ").contains("cover-image") == true {
                result.coverHref = href
            }
        } else if lower.hasSuffix("itemref"), let idref = attributeDict["idref"] {
            result.spine.append(idref)
        } else if lower.hasSuffix("meta"), attributeDict["name"]?.lowercased() == "cover" {
            result.coverID = attributeDict["content"]
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if currentTextElement != nil { buffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let lower = elementName.lowercased()
        guard currentTextElement == lower else { return }
        let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if lower.hasSuffix("title"), result.title == nil, !value.isEmpty { result.title = value }
        if lower.hasSuffix("creator"), result.author == nil, !value.isEmpty { result.author = value }
        currentTextElement = nil
        buffer = ""
    }

    func parserDidEndDocument(_ parser: XMLParser) {
        if result.coverHref == nil, let coverID = result.coverID {
            result.coverHref = result.manifest[coverID]
        }
    }
}

struct MOBIImporter {
    static func parse(url: URL) throws -> ParsedDocument {
        let data = try Data(contentsOf: url)
        guard data.count >= 86 else { throw ReaderError.invalidMOBI }
        let recordCount = Int(data.uint16BE(at: 76))
        guard recordCount >= 2, data.count >= 78 + recordCount * 8 else { throw ReaderError.invalidMOBI }

        var offsets: [Int] = []
        for index in 0..<recordCount {
            offsets.append(Int(data.uint32BE(at: 78 + index * 8)))
        }
        offsets.append(data.count)
        guard offsets[0] >= 0, offsets[0] + 16 <= data.count else { throw ReaderError.invalidMOBI }

        let record0 = data.subdata(in: offsets[0]..<min(offsets[1], data.count))
        guard record0.count >= 16 else { throw ReaderError.invalidMOBI }
        let compression = record0.uint16BE(at: 0)
        let textLength = Int(record0.uint32BE(at: 4))
        let textRecordCount = Int(record0.uint16BE(at: 8))
        let encryption = record0.uint16BE(at: 12)
        guard encryption == 0 else { throw ReaderError.encryptedMOBI }

        var encodingValue: UInt32 = 65001
        if record0.count >= 32,
           String(data: record0.subdata(in: 16..<20), encoding: .ascii) == "MOBI" {
            encodingValue = record0.uint32BE(at: 28)
        }

        var output = Data()
        let maxRecord = min(textRecordCount, recordCount - 1)
        if maxRecord <= 0 { throw ReaderError.invalidMOBI }

        for recordIndex in 1...maxRecord {
            let start = offsets[recordIndex]
            let end = min(offsets[recordIndex + 1], data.count)
            guard start >= 0, start < end, end <= data.count else { continue }
            let record = data.subdata(in: start..<end)
            switch compression {
            case 1:
                output.append(record)
            case 2:
                output.append(try palmDocDecompress(record))
            default:
                throw ReaderError.invalidMOBI
            }
            if textLength > 0 && output.count >= textLength { break }
        }

        if textLength > 0 && output.count > textLength {
            output = output.prefix(textLength)
        }

        let text: String
        if encodingValue == 1252 {
            text = String(data: output, encoding: .windowsCP1252) ?? String(decoding: output, as: UTF8.self)
        } else {
            text = String(data: output, encoding: .utf8) ?? String(decoding: output, as: UTF8.self)
        }

        let cleaned = TextTools.htmlToText(text)
        let tokens = TextTools.readingTokens(from: cleaned)
        guard !tokens.isEmpty else { throw ReaderError.emptyDocument }
        return ParsedDocument(
            title: url.deletingPathExtension().lastPathComponent,
            author: nil,
            text: cleaned,
            pageCount: nil,
            tokens: tokens
        )
    }

    private static func palmDocDecompress(_ input: Data) throws -> Data {
        let bytes = [UInt8](input)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count * 2)
        var i = 0

        while i < bytes.count {
            let c = bytes[i]
            i += 1
            switch c {
            case 0x00:
                output.append(0)
            case 0x01...0x08:
                let count = Int(c)
                guard i + count <= bytes.count else { throw ReaderError.invalidMOBI }
                output.append(contentsOf: bytes[i..<(i + count)])
                i += count
            case 0x09...0x7F:
                output.append(c)
            case 0x80...0xBF:
                guard i < bytes.count else { throw ReaderError.invalidMOBI }
                let c2 = bytes[i]
                i += 1
                let pair = (UInt16(c & 0x3F) << 8) | UInt16(c2)
                let distance = Int(pair >> 3)
                let length = Int(pair & 0x7) + 3
                guard distance > 0, distance <= output.count else { throw ReaderError.invalidMOBI }
                for _ in 0..<length {
                    output.append(output[output.count - distance])
                }
            default:
                output.append(0x20)
                output.append(c ^ 0x80)
            }
        }
        return Data(output)
    }
}

extension Data {
    fileprivate func uint16BE(at offset: Int) -> UInt16 {
        guard offset + 1 < count else { return 0 }
        return (UInt16(self[offset]) << 8) | UInt16(self[offset + 1])
    }

    fileprivate func uint32BE(at offset: Int) -> UInt32 {
        guard offset + 3 < count else { return 0 }
        return (UInt32(self[offset]) << 24) |
            (UInt32(self[offset + 1]) << 16) |
            (UInt32(self[offset + 2]) << 8) |
            UInt32(self[offset + 3])
    }
}

struct TextTools {
    static func words(from text: String) -> [String] {
        readingTokens(from: text).map(\.text)
    }

    static func normalize(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "[\\t ]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func htmlToRichText(_ html: String) -> RichHTMLContent {
        guard let regex = try? NSRegularExpression(pattern: #"(?is)<(?:img|image)\b[^>]*>"#) else {
            let text = htmlToText(html)
            return RichHTMLContent(text: text, images: [], tokens: readingTokens(from: text))
        }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        var descriptors: [(range: NSRange, marker: String, source: String, altText: String?)] = []

        for (index, match) in matches.enumerated() {
            let tag = nsHTML.substring(with: match.range)
            guard let source = htmlAttribute("src", in: tag)
                    ?? htmlAttribute("xlink:href", in: tag)
                    ?? htmlAttribute("href", in: tag),
                  !source.isEmpty else { continue }
            let alt = htmlAttribute("alt", in: tag) ?? htmlAttribute("title", in: tag)
            descriptors.append((
                range: match.range,
                marker: "\u{E100}\(index)\u{E101}",
                source: source,
                altText: alt?.isEmpty == false ? alt : nil
            ))
        }

        var markedHTML = html
        for descriptor in descriptors.reversed() {
            guard let range = Range(descriptor.range, in: markedHTML) else { continue }
            markedHTML.replaceSubrange(range, with: " \(descriptor.marker) ")
        }

        var text = htmlToText(markedHTML)
        let markedTokens = readingTokens(from: text)
        let descriptorsByMarker = Dictionary(uniqueKeysWithValues: descriptors.map { ($0.marker, $0) })
        var references: [RichHTMLContent.ImageReference] = []
        var contentTokens: [ReadingToken] = []
        var startsParagraphAfterImage = false
        for var token in markedTokens {
            if let descriptor = descriptorsByMarker[token.text] {
                references.append(RichHTMLContent.ImageReference(
                    source: descriptor.source,
                    altText: descriptor.altText,
                    anchorWordIndex: contentTokens.count
                ))
                startsParagraphAfterImage = true
            } else {
                if startsParagraphAfterImage { token.startsParagraph = true }
                startsParagraphAfterImage = false
                contentTokens.append(token)
            }
        }
        for descriptor in descriptors.reversed() {
            guard let markerRange = text.range(of: descriptor.marker) else { continue }
            text.replaceSubrange(markerRange, with: "\n\n")
        }
        let normalized = normalize(text)
        return RichHTMLContent(text: normalized, images: references, tokens: contentTokens)
    }

    static func htmlToText(_ html: String) -> String {
        var value = html
        value = value.replacingOccurrences(of: "(?is)<(script|style).*?>.*?</\\1>", with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: "(?i)<(strong|b)(?:\\s[^>]*)?>", with: emphasisStart, options: .regularExpression)
        value = value.replacingOccurrences(of: "(?i)</(strong|b)>", with: emphasisEnd, options: .regularExpression)
        value = value.replacingOccurrences(of: "(?i)<(em|i)(?:\\s[^>]*)?>", with: italicStart, options: .regularExpression)
        value = value.replacingOccurrences(of: "(?i)</(em|i)>", with: italicEnd, options: .regularExpression)
        value = value.replacingOccurrences(of: "(?i)<h[1-6](?:\\s[^>]*)?>", with: emphasisStart, options: .regularExpression)
        value = value.replacingOccurrences(of: "(?i)</h[1-6]>", with: emphasisEnd + "\n\n", options: .regularExpression)
        value = value.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        value = value.replacingOccurrences(of: "(?i)</(p|div|li|blockquote|section|article)>", with: "\n\n", options: .regularExpression)
        value = value.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let entities: [String: String] = [
            "&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
            "&#39;": "'", "&apos;": "'", "&mdash;": "—", "&ndash;": "–", "&hellip;": "…",
            "&ldquo;": "“", "&rdquo;": "”", "&lsquo;": "‘", "&rsquo;": "’"
        ]
        for (entity, replacement) in entities { value = value.replacingOccurrences(of: entity, with: replacement) }
        value = decodeNumericEntities(value)
        return normalize(value)
    }

    static func readingTokens(from text: String) -> [ReadingToken] {
        var tokens: [ReadingToken] = []
        var buffer = ""
        var emphasisDepth = 0
        var italicDepth = 0
        var startsParagraph = true

        func flush() {
            guard !buffer.isEmpty else { return }
            if ReadingToken.isTrailingPunctuation(buffer), !tokens.isEmpty, !startsParagraph {
                tokens[tokens.count - 1].text.append(contentsOf: buffer)
                buffer = ""
                return
            }
            tokens.append(ReadingToken(
                text: buffer,
                isEmphasized: emphasisDepth > 0,
                isItalic: italicDepth > 0,
                startsParagraph: startsParagraph
            ))
            buffer = ""
            startsParagraph = false
        }

        for character in text {
            if character == emphasisStartCharacter {
                flush()
                emphasisDepth += 1
            } else if character == emphasisEndCharacter {
                flush()
                emphasisDepth = max(0, emphasisDepth - 1)
            } else if character == italicStartCharacter {
                flush()
                italicDepth += 1
            } else if character == italicEndCharacter {
                flush()
                italicDepth = max(0, italicDepth - 1)
            } else if character.isWhitespace {
                flush()
                if character == "\n" { startsParagraph = true }
            } else {
                buffer.append(character)
            }
        }
        flush()
        return tokens
    }

    static func inferredChapters(from tokens: [ReadingToken]) -> [DocumentChapter] {
        guard !tokens.isEmpty else { return [] }
        var starts = [0]
        for index in tokens.indices.dropFirst() where tokens[index].startsParagraph {
            starts.append(index)
        }

        var chapters: [DocumentChapter] = []
        for (offset, start) in starts.enumerated() {
            let end = offset + 1 < starts.count ? starts[offset + 1] : tokens.count
            let paragraph = tokens[start..<end]
            guard paragraph.count <= 14, paragraph.contains(where: \.isEmphasized) else { continue }
            let title = ReadingToken.joinedText(paragraph)
            guard title.count <= 120 else { continue }
            chapters.append(DocumentChapter(id: UUID(), title: title, startWordIndex: start))
        }
        return chapters
    }

    static func firstHeading(from html: String) -> String? {
        let patterns = ["(?is)<h[1-3][^>]*>(.*?)</h[1-3]>", "(?is)<title[^>]*>(.*?)</title>"]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: html) else { continue }
            let title = words(from: htmlToText(String(html[range]))).joined(separator: " ")
            if !title.isEmpty { return title }
        }
        return nil
    }

    private static let emphasisStart = "\u{E000}"
    private static let emphasisEnd = "\u{E001}"
    private static let italicStart = "\u{E002}"
    private static let italicEnd = "\u{E003}"
    private static let emphasisStartCharacter: Character = "\u{E000}"
    private static let emphasisEndCharacter: Character = "\u{E001}"
    private static let italicStartCharacter: Character = "\u{E002}"
    private static let italicEndCharacter: Character = "\u{E003}"

    private static func htmlAttribute(_ name: String, in tag: String) -> String? {
        let escapedName = NSRegularExpression.escapedPattern(for: name)
        let quotedPattern = #"(?i)\b\#(escapedName)\s*=\s*(["'])(.*?)\1"#
        if let regex = try? NSRegularExpression(pattern: quotedPattern),
           let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
           match.numberOfRanges > 2,
           let range = Range(match.range(at: 2), in: tag) {
            return htmlToText(String(tag[range]))
        }

        let unquotedPattern = #"(?i)\b\#(escapedName)\s*=\s*([^\s>]+)"#
        if let regex = try? NSRegularExpression(pattern: unquotedPattern),
           let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
           match.numberOfRanges > 1,
           let range = Range(match.range(at: 1), in: tag) {
            return htmlToText(String(tag[range]))
        }
        return nil
    }

    private static func decodeNumericEntities(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);") else { return text }
        let ns = text as NSString
        var result = text
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed()
        for match in matches {
            guard match.numberOfRanges == 2 else { continue }
            let body = ns.substring(with: match.range(at: 1))
            let value: UInt32?
            if body.lowercased().hasPrefix("x") {
                value = UInt32(body.dropFirst(), radix: 16)
            } else {
                value = UInt32(body, radix: 10)
            }
            if let scalar = value.flatMap(UnicodeScalar.init) {
                let range = Range(match.range, in: result)!
                result.replaceSubrange(range, with: String(Character(scalar)))
            }
        }
        return result
    }
}
