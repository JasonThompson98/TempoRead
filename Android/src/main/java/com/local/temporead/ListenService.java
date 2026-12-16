package com.local.temporead;

import android.app.*;
import android.content.*;
import android.media.*;
import android.media.session.*;
import android.os.*;
import android.speech.tts.*;
import java.util.*;

public class ListenService extends Service {
    static final String CHANNEL = "narration";
    static final int NOTICE = 17;
    final Handler main = new Handler(Looper.getMainLooper());
    final LocalBinder binder = new LocalBinder();
    class LocalBinder extends Binder {
        ListenService service() { return ListenService.this; }
    }
    public IBinder onBind(Intent intent) { return binder; }

    static class Passage {
        final int first, end;
        final String text;
        final int[] offsets;
        Passage(String[] words, int start, boolean preview) {
            first = start;
            offsets = new int[Math.min(words.length-start, preview ? 12 : 40)];
            StringBuilder s = new StringBuilder();
            int n = 0;
            while (n < offsets.length) {
                String word = words[first+n];
                if (s.length()+word.length()+1 > 3500 && n>0) break;
                if (n>0) s.append(' ');
                offsets[n++] = s.length();
                s.append(word);
                if (word.matches(".*[.!?…。！？][’”\\\"]?") || s.length() >= 300) break;
            }
            end = first+n;
            text = s.toString();
        }
        int index(int offset) {
            if (offset<0 || offset>=text.length()) return -1;
            int i = Arrays.binarySearch(offsets,0,end-first,offset);
            return first + (i<0 ? -i-2 : i);
        }
    }

    SharedPreferences prefs;
    TextToSpeech speech;
    MediaSession session;
    AudioManager audio;
    AudioFocusRequest focus;
    final AudioAttributes attributes = new AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build();
    boolean ready, running, preview, failed;
    String book, ticket, error;
    String[] words;
    int position, seen, serial;
    long elapsed, started, deadline;
    Passage passage;
    Runnable observer;
    final Runnable timeout = () -> { deadline=0; pause(); };
    final BroadcastReceiver unplugged = new BroadcastReceiver() {
        public void onReceive(Context context, Intent intent) { if (running) pause(); }
    };

    public void onCreate() {
        super.onCreate();
        prefs = getSharedPreferences("library",MODE_PRIVATE);
        audio = getSystemService(AudioManager.class);
        focus = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(attributes).setWillPauseWhenDucked(true)
            .setOnAudioFocusChangeListener(change -> { if (change<0 && running) pause(); },main).build();
        IntentFilter filter = new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY);
        if (Build.VERSION.SDK_INT>=33) registerReceiver(unplugged,filter,RECEIVER_NOT_EXPORTED);
        else registerReceiver(unplugged,filter);
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel(CHANNEL,"Narration",NotificationManager.IMPORTANCE_LOW));
        session = new MediaSession(this,"TempoRead");
        session.setCallback(new MediaSession.Callback() {
            public void onPlay() { if (!running && book!=null) play(false); }
            public void onPause() { pause(); }
            public void onStop() { pause(); hide(); }
            public void onSkipToNext() { skipSentence(true); }
            public void onSkipToPrevious() { skipSentence(false); }
        },main);
    }

    void init() {
        if (speech!=null && !failed) return;
        if (speech!=null) speech.shutdown();
        failed=false;
        speech = new TextToSpeech(this,status -> main.post(()->{
            if (speech==null) return;
            if (status!=TextToSpeech.SUCCESS) {
                failed=true;
                fail("Enable an Android text-to-speech engine in system settings.");
                return;
            }
            speech.setAudioAttributes(attributes);
            speech.setOnUtteranceProgressListener(new UtteranceProgressListener() {
                public void onStart(String id) {}
                public void onRangeStart(String id,int start,int end,int frame) {
                    main.post(()->range(id,start));
                }
                public void onDone(String id) { main.post(()->done(id)); }
                public void onError(String id) { main.post(()->{
                    if (id.equals(ticket)) fail("Speech failed. Try another installed voice.");
                }); }
                public void onStop(String id,boolean interrupted) {
                    main.post(()->{ if (id.equals(ticket)) pause(); });
                }
            });
            ready=true;
            if (running) speak();
        }));
    }

    List<Voice> voices() {
        List<Voice> result=new ArrayList<>();
        Set<Voice> all=ready?speech.getVoices():null;
        if (all!=null) for (Voice voice:all) {
            if (!voice.isNetworkConnectionRequired() &&
                (voice.getFeatures()==null || !voice.getFeatures().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)))
                result.add(voice);
        }
        result.sort(Comparator.comparing((Voice v)->v.getLocale().getDisplayName())
            .thenComparing(Voice::getName));
        return result;
    }

    Voice preferred() {
        Voice best=null;
        Locale language=Locale.getDefault();
        Voice def=speech.getDefaultVoice();
        if (def!=null) language=def.getLocale();
        String name=prefs.getString("voice","");
        int score=-1;
        for (Voice v:voices()) {
            if (v.getName().equals(name)) return v;
            if (!name.isEmpty() || !language.getLanguage().equals(v.getLocale().getLanguage())) continue;
            int rank=v.getQuality()+(language.equals(v.getLocale())?1000:0);
            if (rank>score) { best=v; score=rank; }
        }
        return best;
    }

    void attach(String id,String[] tokens,int pos,int read,long ms) {
        if (!id.equals(book)) {
            clear();
            book=id;
            words=tokens;
            session.setMetadata(new MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE,prefs.getString(id,"TempoRead"))
                .putString(MediaMetadata.METADATA_KEY_ARTIST,"TempoRead").build());
        }
        if (!running) { position=pos; seen=read; elapsed=ms; }
        init();
    }

    void timer(int minutes) {
        main.removeCallbacks(timeout);
        deadline=minutes==0?0:SystemClock.elapsedRealtime()+minutes*60000L;
        if (minutes>0) main.postDelayed(timeout,minutes*60000L);
    }

    void play(boolean sample) {
        if (running) pause();
        if (words==null || position>=words.length) return;
        preview=sample;
        error=null;
        running=true;
        started=SystemClock.elapsedRealtime();
        try {
            startForegroundService(new Intent(this,ListenService.class));
            session.setActive(true);
            startForeground(NOTICE,notification());
            if (audio.requestAudioFocus(focus)!=AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
                fail("Audio is in use. Try again when it is available.");
                return;
            }
            changed();
            init();
            if (ready) speak();
        } catch (IllegalStateException e) { fail("Open TempoRead to resume listening."); }
    }

    public int onStartCommand(Intent intent,int flags,int startId) {
        if (intent!=null && book!=null) {
            switch (intent.getIntExtra("key",0)) {
                case android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS: skipSentence(false); break;
                case android.view.KeyEvent.KEYCODE_MEDIA_NEXT: skipSentence(true); break;
                case android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
                    if (running) pause(); else play(false);
                    break;
            }
        }
        if (!running) stopSelf(startId);
        return START_NOT_STICKY;
    }

    void speak() {
        Voice voice=preferred();
        if (voice==null || speech.setVoice(voice)!=TextToSpeech.SUCCESS) {
            fail("Choose an installed offline voice or download voice data in Android speech settings.");
            return;
        }
        speech.setSpeechRate(prefs.getFloat("speechRate",1f));
        next();
    }

    void next() {
        passage=new Passage(words,position,preview);
        ticket="read-"+(++serial);
        if (passage.text.length()>TextToSpeech.getMaxSpeechInputLength() ||
            speech.speak(passage.text,TextToSpeech.QUEUE_ADD,null,ticket)!=TextToSpeech.SUCCESS)
            fail("Unable to speak this passage. Try skipping ahead or changing voices.");
    }

    void range(String id,int offset) {
        if (!id.equals(ticket) || preview) return;
        int at=passage.index(offset);
        if (at>position) advance(at);
    }

    void advance(int at) {
        seen+=at-position;
        position=at;
        if (seen%10==0 || position==passage.end) save();
        changed();
    }

    void done(String id) {
        if (!id.equals(ticket)) return;
        if (preview) { pause(); return; }
        advance(passage.end);
        if (position==words.length) { timer(0); pause(); }
        else next();
    }

    void seek(int delta) {
        if (book != null) seekTo(position + delta, false);
    }

    void skipSentence(boolean forward) {
        if (book == null) return;
        int target = Sentences.target(words, position, forward);
        if (target != position) seekTo(target, false);
    }

    void seekTo(int target, boolean startPlayback) {
        if (book == null) return;
        boolean resume=running && !preview;
        pause();
        position=Math.max(0,Math.min(words.length,target));
        save();
        changed();
        if ((resume || startPlayback) && position<words.length) play(false);
    }

    void save() {
        if (book==null || preview) return;
        long now=SystemClock.elapsedRealtime();
        if (running) elapsed+=now-started;
        started=now;
        prefs.edit().putInt(book+"pos",position).putInt(book+"seen",seen)
            .putLong(book+"ms",elapsed).putLong(book+"date",System.currentTimeMillis()).apply();
    }

    void changed() { if (observer!=null) observer.run(); }
    void fail(String message) { error=message; pause(); }

    // MediaSession notifications are exempt from POST_NOTIFICATIONS on Android 13+.
    @android.annotation.SuppressLint("NotificationPermission")
    void pause() {
        if (!running) return;
        ticket=null;
        save();
        running=false;
        if (ready) speech.stop();
        audio.abandonAudioFocusRequest(focus);
        stopForeground(STOP_FOREGROUND_REMOVE);
        if (preview || position==words.length || error!=null) hide();
        else if (session.isActive()) {
            getSystemService(NotificationManager.class).notify(NOTICE,notification());
        }
        preview=false;
        stopSelf();
        changed();
    }

    void hide() {
        session.setActive(false);
        getSystemService(NotificationManager.class).cancel(NOTICE);
    }

    void clear() {
        pause();
        timer(0);
        hide();
        book=null;
        words=null;
        error=null;
    }

    Notification notification() {
        long actions=PlaybackState.ACTION_PLAY|PlaybackState.ACTION_PAUSE|PlaybackState.ACTION_PLAY_PAUSE
            |PlaybackState.ACTION_SKIP_TO_NEXT|PlaybackState.ACTION_SKIP_TO_PREVIOUS|PlaybackState.ACTION_STOP;
        session.setPlaybackState(new PlaybackState.Builder().setActions(actions)
            .setState(running?PlaybackState.STATE_PLAYING:PlaybackState.STATE_PAUSED,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN,running?prefs.getFloat("speechRate",1f):0f).build());
        PendingIntent open=PendingIntent.getActivity(this,0,new Intent(this,MainActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP|Intent.FLAG_ACTIVITY_CLEAR_TOP),PendingIntent.FLAG_IMMUTABLE);
        session.setSessionActivity(open);
        return new Notification.Builder(this,CHANNEL)
            .setSmallIcon(android.R.drawable.ic_media_play).setContentTitle(prefs.getString(book,"TempoRead"))
            .setContentText(preview?"Voice preview":running?"Listening":"Paused").setContentIntent(open)
            .setOnlyAlertOnce(true).setOngoing(running)
            .addAction(action(android.R.drawable.ic_media_previous,"Replay sentence",android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS))
            .addAction(action(running?android.R.drawable.ic_media_pause:android.R.drawable.ic_media_play,
                running?"Pause":"Play",android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
            .addAction(action(android.R.drawable.ic_media_next,"Next sentence",android.view.KeyEvent.KEYCODE_MEDIA_NEXT))
            .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken())
                .setShowActionsInCompactView(0,1,2)).build();
    }

    Notification.Action action(int icon,String title,int code) {
        Intent intent=new Intent(this,ListenService.class).putExtra("key",code);
        return new Notification.Action.Builder(icon,title,PendingIntent.getService(this,code,intent,
            PendingIntent.FLAG_IMMUTABLE)).build();
    }

    public void onDestroy() {
        observer=null;
        clear();
        unregisterReceiver(unplugged);
        session.release();
        if (speech!=null) speech.shutdown();
        speech=null;
        super.onDestroy();
    }
}
