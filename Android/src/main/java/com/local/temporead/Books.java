package com.local.temporead;

import android.graphics.Bitmap;
import com.tom_roush.pdfbox.rendering.PDFRenderer;
import com.tom_roush.pdfbox.pdmodel.PDDocument;
import com.tom_roush.pdfbox.text.PDFTextStripper;
import org.jsoup.Jsoup;
import org.jsoup.nodes.Document;
import org.jsoup.nodes.Element;
import org.jsoup.nodes.TextNode;
import org.jsoup.parser.Parser;
import java.io.*;
import java.net.URI;
import java.nio.ByteBuffer;
import java.util.*;
import java.util.zip.*;
import java.util.regex.*;

final class Books {
    String title, author = "", text;
    int pages;
    byte[] cover;
    final List<Illustration> illustrations = new ArrayList<>();

    static final class Illustration {
        final int word;
        final byte[] data;
        final String alt;

        Illustration(int word, byte[] data, String alt) {
            this.word = word;
            this.data = data;
            this.alt = alt;
        }
    }
    private static final int LIMIT = 6 * 1024 * 1024;

    static Books read(File file, String name) throws IOException {
        Books book = new Books();
        book.title = name.replaceFirst("(?i)\\.(pdf|epub|mobi|txt)$", "");
        String ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase(Locale.ROOT);
        switch (ext) {
            case "pdf":
                try (PDDocument doc = PDDocument.load(file)) {
                    if (!doc.getCurrentAccessPermission().canExtractContent())
                        throw new IOException("This PDF restricts text extraction.");
                    book.pages = doc.getNumberOfPages();
                    PDFTextStripper stripper = new PDFTextStripper();
                    StringBuilder body = new StringBuilder();
                    for (int p = 1; p <= book.pages; p += 50) {
                        stripper.setStartPage(p);
                        stripper.setEndPage(p + 49);
                        body.append(stripper.getText(doc)).append(' ');
                        check(body.length() <= LIMIT);
                    }
                    book.text = body.toString();
                    book.cover = pdfCover(doc);
                }
                break;
            case "epub": book.epub(file); break;
            case "mobi": book.text = mobi(file); break;
            case "txt":
                try (InputStream input = new FileInputStream(file)) {
                    book.text = new String(bytes(input, LIMIT), "UTF-8");
                }
                break;
            default: throw new IOException("Choose an EPUB, MOBI, PDF or TXT file.");
        }
        book.text = book.text.replaceAll("[\\s\\p{Z}]+", " ").trim();
        if (book.text.isEmpty()) throw new IOException("No readable text found. Scans need OCR first.");
        return book;
    }

    static void check(boolean ok) throws IOException {
        if (!ok) throw new IOException("Invalid, unsupported or oversized book.");
    }

    static byte[] bytes(InputStream in, int max) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[16384];
        int n;
        while ((n = in.read(buf)) != -1) {
            check(out.size() + n <= max);
            out.write(buf, 0, n);
        }
        return out.toByteArray();
    }

    private static byte[] pdfCover(PDDocument pdf) {
        if (pdf.getNumberOfPages() == 0) return null;
        try (ByteArrayOutputStream output = new ByteArrayOutputStream()) {
            com.tom_roush.pdfbox.pdmodel.common.PDRectangle page = pdf.getPage(0).getCropBox();
            float scale = 320f / Math.max(1f, Math.max(page.getWidth(), page.getHeight()));
            Bitmap preview = new PDFRenderer(pdf).renderImage(0, scale);
            try {
                return preview.compress(Bitmap.CompressFormat.PNG, 100, output) ? output.toByteArray() : null;
            } finally {
                preview.recycle();
            }
        } catch (IOException | RuntimeException ignored) {
            return null;
        }
    }

    private int imageBudget = 24 * 1024 * 1024;
    private final Map<String, byte[]> epubImages = new HashMap<>();

    private byte[] image(ZipFile zip, URI base, String href) {
        if (href == null || href.isEmpty()) return null;
        try {
            URI uri = base.resolve(href.replace(" ", "%20"));
            String path = uri.getPath();
            if (uri.isAbsolute() || uri.getRawAuthority() != null || path == null || !path.startsWith("/")) return null;
            if (epubImages.containsKey(path)) return epubImages.get(path);
            epubImages.put(path, null);
            ZipEntry item = zip.getEntry(path.substring(1));
            if (item == null || imageBudget == 0) return null;
            try (InputStream input = zip.getInputStream(item)) {
                byte[] data = bytes(input, Math.min(imageBudget, 6 * 1024 * 1024));
                imageBudget -= data.length;
                epubImages.put(path, data);
                return data;
            }
        } catch (IOException | IllegalArgumentException ignored) {
            return null;
        }
    }

    private int budget = 32 * 1024 * 1024;

    private Document entry(ZipFile zip, String path, boolean xml) throws IOException {
        ZipEntry item = zip.getEntry(path);
        check(item != null);
        try (InputStream in = zip.getInputStream(item)) {
            byte[] data = bytes(in, Math.min(budget, LIMIT));
            budget -= data.length;
            return Jsoup.parse(new String(data, "UTF-8"), "",
                xml ? Parser.xmlParser() : Parser.htmlParser());
        }
    }

    private void epub(File file) throws IOException {
        try (ZipFile zip = new ZipFile(file)) {
            String opf = entry(zip, "META-INF/container.xml", true).select("rootfile").attr("full-path");
            Document doc = entry(zip, opf, true);
            String label = doc.select("dc|title, metadata > title").first() == null ? "" :
                doc.select("dc|title, metadata > title").first().text();
            if (!label.isEmpty()) title = label;
            author = doc.select("dc|creator").text();
            URI base = new URI(null, null, "/" + opf, null);
            Map<String,String> manifest = new HashMap<>();
            String legacyCover = doc.select("metadata > meta[name=cover]").attr("content");
            String explicitCover = null, namedCover = null;
            for (Element item : doc.select("manifest > item")) {
                String href = item.attr("href");
                manifest.put(item.id(), href);
                if (Arrays.asList(item.attr("properties").split("\\s+")).contains("cover-image") ||
                    (!legacyCover.isEmpty() && item.id().equals(legacyCover))) explicitCover = href;
                if (item.attr("media-type").startsWith("image/") &&
                    href.toLowerCase(Locale.ROOT).contains("cover")) namedCover = href;
            }
            cover = image(zip, base, explicitCover);
            if (cover == null) cover = image(zip, base, namedCover);
            String marker = "TempoReadImage" + UUID.randomUUID().toString().replace("-", "");
            StringBuilder body = new StringBuilder();
            int words = 0;
            for (Element ref : doc.select("spine > itemref")) {
                String href = manifest.get(ref.attr("idref"));
                if (href == null) continue;
                URI chapter = base.resolve(href.replace(" ", "%20"));
                String path = chapter.getPath();
                check(!chapter.isAbsolute() && chapter.getRawAuthority() == null && path != null && path.startsWith("/"));
                Element content = entry(zip, path.substring(1), false).body();
                List<Illustration> embedded = new ArrayList<>();
                for (Element element : content.select("img, image")) {
                    if (illustrations.size() + embedded.size() >= 256) break;
                    String source = element.hasAttr("src") ? element.attr("src") : element.attr("href");
                    if (source.isEmpty()) source = element.attr("xlink:href");
                    byte[] data = image(zip, chapter, source);
                    if (data == null) continue;
                    element.before(new TextNode(" " + marker + embedded.size() + " "));
                    embedded.add(new Illustration(0, data, element.attr("alt")));
                }
                Matcher tokens = Pattern.compile("[^\\s\\p{Z}]+").matcher(content.text());
                while (tokens.find()) {
                    String token = tokens.group();
                    if (token.startsWith(marker)) {
                        Illustration item = embedded.get(Integer.parseInt(token.substring(marker.length())));
                        illustrations.add(new Illustration(words, item.data, item.alt));
                    } else {
                        body.append(token).append(' ');
                        words++;
                    }
                }
                check(body.length() <= LIMIT);
            }
            text = body.toString();
        } catch (java.net.URISyntaxException e) {
            throw new IOException("Invalid EPUB path.", e);
        }
    }

    private static String mobi(File file) throws IOException {
        try (RandomAccessFile in = new RandomAccessFile(file, "r")) {
            in.seek(76);
            int count = in.readUnsignedShort();
            int[] offsets = new int[count+1];
            for (int i = 0; i < count; i++) {
                offsets[i] = in.readInt();
                in.skipBytes(4);
                check(offsets[i] >= 78 + 8*count && (i == 0 || offsets[i] >= offsets[i-1]));
            }
            offsets[count] = (int) in.length();
            check(count >= 2 && offsets[count-1] <= offsets[count]);
            in.seek(offsets[0]);
            int compression = in.readUnsignedShort();
            check(compression == 1 || compression == 2);
            in.skipBytes(2);
            int length = in.readInt();
            int records = in.readUnsignedShort();
            check(length > 0 && length <= LIMIT && records < count);
            in.skipBytes(2);
            if (in.readUnsignedShort() != 0) throw new IOException("Encrypted MOBI is unsupported.");
            in.seek(offsets[0]+28);
            String charset = offsets[1] - offsets[0] >= 32 && in.readInt() == 65001 ?
                "UTF-8" : "windows-1252";
            ByteBuffer out = ByteBuffer.allocate(length);
            for (int i = 1; i <= records && out.hasRemaining(); i++) {
                in.seek(offsets[i]);
                int size = offsets[i+1] - offsets[i];
                check(size <= 65536);
                byte[] data = new byte[size];
                in.readFully(data);
                for (int j = 0; j < size && out.hasRemaining(); ) {
                    int b = data[j++] & 255;
                    if (compression == 1 || b == 0 || (b >= 9 && b < 128)) out.put((byte)b);
                    else if (b <= 8) {
                        check(j+b <= size);
                        out.put(data, j, Math.min(b, out.remaining()));
                        j += b;
                    } else if (b >= 192) {
                        out.put((byte)32);
                        if (out.hasRemaining()) out.put((byte)(b ^ 128));
                    } else {
                        check(j < size);
                        int pair = ((b & 63)<<8) | (data[j++] & 255);
                        int distance = pair >> 3;
                        check(distance > 0 && distance <= out.position());
                        for (int n = (pair & 7)+3; n > 0 && out.hasRemaining(); n--)
                            out.put(out.get(out.position()-distance));
                    }
                }
            }
            check(!out.hasRemaining());
            return Jsoup.parse(new String(out.array(), charset)).text();
        }
    }
}
