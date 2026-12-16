package com.local.temporead;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;
import android.os.Looper;
import java.io.*;
import java.nio.file.Files;
import java.util.concurrent.TimeUnit;
import java.util.zip.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import com.tom_roush.pdfbox.pdmodel.*;
import com.tom_roush.pdfbox.pdmodel.font.PDType1Font;

@RunWith(RobolectricTestRunner.class)
@Config(sdk={26,35}, qualifiers="w360dp-h800dp")
public class ReaderTest {
    MainActivity app;
    File file;

    @Before public void setup() throws Exception {
        app=Robolectric.buildActivity(MainActivity.class).setup().get();
        file=File.createTempFile("book","tmp",app.getCacheDir());
    }

    @Test public void reading() throws Exception {
        Books book=new Books();
        book.title="Test";
        book.text="One two three four five six seven eight nine ten";
        app.saveBook(book);
        MainActivity.IO.submit(()->{}).get();
        shadowOf(Looper.getMainLooper()).idle();
        assertEquals("One",app.passage.getText().toString());
        app.rate(3000);
        assertEquals(2000,app.wpm);
        app.rate(0);
        assertEquals(10,app.wpm);
        app.rate(300);
        app.toggle();
        shadowOf(Looper.getMainLooper()).idleFor(201,TimeUnit.MILLISECONDS);
        assertEquals(1,app.pos);
        app.onPause();
        shadowOf(Looper.getMainLooper()).idleFor(1,TimeUnit.SECONDS);
        assertEquals(1,app.pos);
        String key=app.id;
        app.library();
        app.open(key);
        MainActivity.IO.submit(()->{}).get();
        shadowOf(Looper.getMainLooper()).idle();
        assertEquals(1,app.pos);
        app.mode=2;
        app.reader();
        assertTrue(app.passage.getText().toString().contains("two three"));
        app.mode=3;
        app.reader();
        assertEquals("two three four",app.passage.getText().toString());
        app.toggle();
        shadowOf(Looper.getMainLooper()).idleFor(2,TimeUnit.SECONDS);
        assertEquals(10,app.pos);
        assertFalse(app.playing);
        app.toggle();
        assertEquals(0,app.pos);
        app.mode=0;
        app.reader();
        app.toggle();
        assertEquals(10,app.pos);
    }

    void entry(ZipOutputStream zip,String name,String text) throws Exception {
        zip.putNextEntry(new ZipEntry(name));
        zip.write(text.getBytes("UTF-8"));
        zip.closeEntry();
    }

    @Test public void epub() throws Exception {
        try (ZipOutputStream zip=new ZipOutputStream(new FileOutputStream(file))) {
            entry(zip,"META-INF/container.xml","<container><rootfile full-path='O/content.opf'/></container>");
            entry(zip,"O/content.opf","<package><metadata><dc:title>Story</dc:title></metadata>"+
                "<manifest><item id='a' href='a.xhtml'/><item id='b' href='b%20c.xhtml'/>"+
                "<item id='art' href='art.png' media-type='image/png' properties='cover-image'/></manifest>"+
                "<spine><itemref idref='b'/><itemref idref='a'/></spine></package>");
            entry(zip,"O/a.xhtml","<p>last</p>");
            entry(zip,"O/b c.xhtml","<p>first &amp; <img src='art.png' alt='Map'/> middle</p>");
            entry(zip,"O/art.png","image fixture");
        }
        Books b=Books.read(file,"x.epub");
        assertEquals("Story",b.title);
        assertEquals("first & middle last",b.text);
        assertNotNull(b.cover);
        assertEquals(1, b.illustrations.size());
        assertEquals(2, b.illustrations.get(0).word);
        assertEquals("Map", b.illustrations.get(0).alt);
    }

    @Test public void annotationBackupMergesOnlyTheSameBook() throws Exception {
        String book = "test-book";
        ReaderAnnotations.Entry note = new ReaderAnnotations.Entry(
            "anchor", "Note", 0, 1, "First sentence", "My note");
        byte[] text = "First sentence.".getBytes("UTF-8");
        ReaderAnnotations.save(app.prefs, book, java.util.Collections.singletonList(note));
        java.util.List<ReaderAnnotations.Entry> local = ReaderAnnotations.load(app.prefs, book, 2);
        String backup = ReaderAnnotations.backup(text, local).toString();
        assertEquals("My note", local.get(0).note);
        assertEquals(1, ReaderAnnotations.restore(backup, text, 2, local).size());
        assertEquals(1, ReaderAnnotations.restore(backup, text, 2, java.util.Collections.emptyList()).size());
        try {
            ReaderAnnotations.restore(backup, "Other edition.".getBytes("UTF-8"), 2, local);
            fail("Restored to a different edition");
        } catch (org.json.JSONException expected) {
            assertTrue(expected.getMessage().contains("edition"));
        }
    }

    @Test public void mobi() throws Exception {
        try (RandomAccessFile f=new RandomAccessFile(file,"rw")) {
            f.seek(76);
            f.writeShort(2);
            f.writeInt(96);
            f.seek(86);
            f.writeInt(112);
            f.seek(96);
            f.writeShort(2);
            f.writeShort(0);
            f.writeInt(6);
            f.writeShort(1);
            f.seek(112);
            f.writeBytes("abc");
            f.writeByte(128);
            f.writeByte(24);
            assertEquals("abcabc",Books.read(file,"x.mobi").text);
            f.seek(108);
            f.writeShort(1);
            assertThrows(IOException.class,()->Books.read(file,"x.mobi"));
        }
    }

    @Test public void pdf() throws Exception {
        try (PDDocument pdf=new PDDocument()) {
            PDPage page=new PDPage();
            pdf.addPage(page);
            try (PDPageContentStream out=new PDPageContentStream(pdf,page)) {
                out.beginText();
                out.setFont(PDType1Font.HELVETICA,12);
                out.newLineAtOffset(50,500);
                out.showText("Read me");
                out.endText();
            }
            pdf.save(file);
        }
        Books b=Books.read(file,"x.pdf");
        assertEquals("Read me",b.text);
        assertEquals(1,b.pages);
    }

    @Test public void text() throws Exception {
        Files.write(file.toPath(),"one\n  two".getBytes("UTF-8"));
        assertEquals("one two",Books.read(file,"a.txt").text);
    }
}
