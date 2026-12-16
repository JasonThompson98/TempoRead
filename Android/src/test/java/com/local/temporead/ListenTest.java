package com.local.temporead;

import android.os.Looper;
import android.os.SystemClock;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import java.util.concurrent.TimeUnit;
import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;

@RunWith(RobolectricTestRunner.class)
@Config(sdk={26,35}, qualifiers="w360dp-h800dp")
public class ListenTest {
    ListenService service;
    String[] words={"First","😀","third.","Last","word."};

    @Before public void setup() {
        service=Robolectric.buildService(ListenService.class).create().get();
        service.book="test";
        service.words=words;
        service.running=true;
        service.started=SystemClock.elapsedRealtime();
        service.passage=new ListenService.Passage(words,0,false);
        service.ticket="first";
    }

    @Test public void utf16AndSentenceBoundary() {
        ListenService.Passage p=service.passage;
        assertEquals("First 😀 third.",p.text);
        assertEquals(1,p.index(7));
        assertEquals(2,p.index(9));
        assertEquals(-1,p.index(p.text.length()));
        assertEquals(3,p.end);
        assertEquals(3,new ListenService.Passage(words,p.end,false).index(0));
    }

    @Test public void sentenceTransportAndDirectSeek() {
        service.running = false;
        service.position = 4;
        service.skipSentence(false);
        assertEquals(3, service.position);
        service.skipSentence(false);
        assertEquals(0, service.position);
        service.skipSentence(true);
        assertEquals(3, service.position);
        service.skipSentence(true);
        assertEquals(3, service.position);
        service.seekTo(1, false);
        assertEquals(1, service.prefs.getInt("testpos", 0));
        assertTrue(Sentences.ends("word！"));
    }

    @Test public void pausePersistsAndRejectsStaleCallbacks() {
        service.range("first",9);
        service.range("first",0);
        service.pause();
        service.range("first",0);
        service.done("first");
        assertEquals(2,service.position);
        assertEquals(2,service.prefs.getInt("testpos",0));
        assertEquals(2,service.seen);
        assertFalse(service.running);
        service.seek(-10);
        assertEquals(0,service.position);
        assertEquals(2,service.seen);
    }

    @Test public void previewLeavesProgressAlone() {
        service.preview=true;
        service.range("first",9);
        service.done("first");
        assertEquals(0,service.position);
        assertFalse(service.running);
        assertEquals(0,service.seen);
    }

    @Test public void passageFallbackAndCompletion() {
        service.position=3;
        service.passage=new ListenService.Passage(words,3,false);
        service.done("first");
        assertEquals(5,service.position);
        assertEquals(2,service.seen);
        assertFalse(service.running);
    }

    @Test public void offlineVoiceAndSpeechSubmission() {
        service.running=false;
        service.init();
        org.robolectric.shadows.ShadowTextToSpeech engine=shadowOf(service.speech);
        engine.getOnInitListener().onInit(android.speech.tts.TextToSpeech.SUCCESS);
        shadowOf(Looper.getMainLooper()).idle();
        for (boolean network:new boolean[]{false,true}) {
            org.robolectric.shadows.ShadowTextToSpeech.addVoice(new android.speech.tts.Voice(
                network?"remote":"local",java.util.Locale.US,300,200,network,java.util.Collections.emptySet()));
        }
        service.prefs.edit().putString("voice","local").apply();
        assertEquals(1,service.voices().size());
        service.play(false);
        assertEquals("First 😀 third.",engine.getLastSpokenText());
        assertEquals("local",engine.getCurrentVoice().getName());
        service.pause();
    }

    @Test public void sleepTimer() {
        service.timer(5);
        service.timer(0);
        shadowOf(Looper.getMainLooper()).idleFor(5,TimeUnit.MINUTES);
        assertTrue(service.running);
        service.timer(5);
        shadowOf(Looper.getMainLooper()).idleFor(5,TimeUnit.MINUTES);
        assertFalse(service.running);
        assertEquals(0,service.deadline);
    }

    @Test public void backgroundReaderAndNotification() {
        MainActivity app=Robolectric.buildActivity(MainActivity.class).setup().get();
        app.id=service.book;
        app.words=words;
        app.mode=MainActivity.LISTEN;
        app.narration=service;
        app.reader();
        assertEquals("Pause",app.play.getText().toString());
        assertEquals(3,service.notification().actions.length);
        app.onPause();
        service.range("first",9);
        assertTrue(service.running);
        app.onResume();
        assertEquals(2,app.pos);
        app.library();
        assertFalse(service.running);
        assertNull(service.book);
    }
}
