package com.local.temporead;

import android.app.*;
import android.content.*;
import android.database.Cursor;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.*;
import android.provider.OpenableColumns;
import android.provider.DocumentsContract;
import android.graphics.drawable.BitmapDrawable;
import android.text.*;
import android.text.style.*;
import android.view.*;
import android.widget.*;
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;

public class MainActivity extends Activity {
    static final String[] MODES = {"Book","Word","Guide","Phrase","Listen"};
    static final String[] THEMES = {"System","Paper","Sepia","Night"};
    static final ExecutorService IO = Executors.newSingleThreadExecutor();
    final Handler clock = new Handler(Looper.getMainLooper());
    SharedPreferences prefs;
    LinearLayout root;
    int bg, ink, muted, card, accent, mode, size, wpm, pageSize;
    String id;
    String[] words;
    int pos, seen;
    long elapsed, start;
    boolean playing, busy, active;
    TextView passage, status, play, speed;
    SeekBar progress;
    ScrollView viewport;

    static final int LISTEN=4;
    private static final int OPEN_BOOK=1, SAVE_ANNOTATIONS=2, OPEN_ANNOTATIONS=3;
    private final ReaderImages images = new ReaderImages(this);
    private NavigableMap<Integer, List<ReaderImages.Asset>> illustrations = new TreeMap<>();
    private List<ReaderAnnotations.Entry> annotations = new ArrayList<>();
    private int firstVisibleWord;
    private int[] wordOffsets = new int[0];
    private int touchWord;
    private String backupBook;
    ListenService narration;
    boolean bound;
    TextView timerButton;
    final ServiceConnection connection=new ServiceConnection() {
        public void onServiceConnected(ComponentName name,IBinder binder) {
            if (!(binder instanceof ListenService.LocalBinder)) return;
            narration=((ListenService.LocalBinder)binder).service();
            if (narration.book!=null && mode==LISTEN && id==null && !busy) {
                id=narration.book;
                words=narration.words;
                copyProgress();
                reader();
            } else if (id!=null && mode==LISTEN) {
                if (id.equals(narration.book)) copyProgress();
                connectReader();
                render();
            }
        }
        public void onServiceDisconnected(ComponentName name) { narration=null; }
    };

    void copyProgress() {
        pos=narration.position;
        seen=narration.seen;
        elapsed=narration.elapsed;
    }

    final Runnable updateSpeech=()->{
        if (id==null || mode!=LISTEN || narration==null || !id.equals(narration.book)) return;
        copyProgress();
        if (active) {
            render();
            showError();
        }
    };

    void showError() {
        if (narration!=null && narration.error!=null) {
            Toast.makeText(this,narration.error,Toast.LENGTH_LONG).show();
            narration.error=null;
        }
    }

    void connectReader() {
        if (narration==null) return;
        if (id.equals(narration.book) && narration.running) copyProgress();
        narration.attach(id,words,pos,seen,elapsed);
        narration.observer=updateSpeech;
    }

    void disconnectReader() {
        if (narration==null || narration.observer!=updateSpeech) return;
        narration.clear();
        narration.observer=null;
    }

    void listenSettings() {
        if (narration==null) return;
        narration.pause();
        String voice=prefs.getString("voice","");
        new AlertDialog.Builder(this).setTitle("Listen").setItems(new String[]{
            "Voice  ·  "+(voice.isEmpty()?"Automatic":voice),
            "Preview from current word",
            "Speech rate  ·  "+prefs.getFloat("speechRate",1f)+"×",
            "Sleep timer  ·  "+timerLabel(),
            "Reading appearance"
        },(d,i)->{
            if (i==0) chooseVoice();
            if (i==1) narration.play(true);
            if (i==2) chooseSpeechRate();
            if (i==3) chooseTimer();
            if (i==4) settings();
        }).show();
    }

    void chooseVoice() {
        if (!narration.ready) {
            narration.init();
            Toast.makeText(this,"Waiting for Android speech services. Check your text-to-speech settings.",Toast.LENGTH_LONG).show();
            return;
        }
        List<android.speech.tts.Voice> voices=narration.voices();
        String[] names=new String[voices.size()+1];
        names[0]="Automatic";
        int selected=0;
        for (int i=0;i<voices.size();i++) {
            android.speech.tts.Voice v=voices.get(i);
            names[i+1]=v.getLocale().getDisplayName()+"  ·  "+v.getName();
            if (v.getName().equals(prefs.getString("voice",""))) selected=i+1;
        }
        new AlertDialog.Builder(this).setTitle("Offline voices").setSingleChoiceItems(names,selected,(d,i)->{
            prefs.edit().putString("voice",i==0?"":voices.get(i-1).getName()).apply();
            d.dismiss();
            listenSettings();
        }).setNegativeButton("Close",null).show();
    }

    void chooseSpeechRate() {
        if (narration==null) return;
        boolean resume=narration.running && !narration.preview;
        narration.pause();
        String[] rates={"0.6","0.75","0.9","1","1.1","1.25","1.5","1.75","2"};
        new AlertDialog.Builder(this).setTitle("Speech rate ×").setItems(rates,(d,i)->{
            prefs.edit().putFloat("speechRate",Float.parseFloat(rates[i])).apply();
            render();
            if (resume) narration.play(false);
        }).show();
    }

    String timerLabel() {
        if (narration==null || narration.deadline==0) return "Off";
        return Math.max(1,(narration.deadline-SystemClock.elapsedRealtime()+59999)/60000)+" min";
    }

    void chooseTimer() {
        if (narration==null) return;
        int[] times={0,5,10,15,30,45,60};
        new AlertDialog.Builder(this).setTitle("Pause narration after").setItems(new String[]{
            "Off","5 min","10 min","15 min","30 min","45 min","60 min"
        },(d,i)->{
            narration.timer(times[i]);
            render();
        }).show();
    }

    public void onCreate(Bundle state) {
        super.onCreate(state);
        PDFBoxResourceLoader.init(getApplicationContext());
        prefs = getSharedPreferences("library", MODE_PRIVATE);
        if (state != null) backupBook = state.getString("backupBook");
        mode = prefs.getInt("mode",1);
        size = prefs.getInt("size",22);
        wpm = prefs.getInt("wpm",300);
        library();
        bound=bindService(new Intent(this,ListenService.class),connection,BIND_AUTO_CREATE);
        if (state != null && state.getString("book") != null) open(state.getString("book"));
    }

    int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }

    void screen() {
        int theme = prefs.getInt("theme",0);
        boolean dark = theme == 3 || (theme == 0 && (getResources().getConfiguration().uiMode & 48)==32);
        bg = dark ? 0xff101923 : theme==2 ? 0xfff4e8ce : 0xfff5f7fa;
        ink = dark ? 0xffedf3fa : 0xff16243b;
        muted = dark ? 0xffaabdd1 : 0xff526177;
        card = dark ? 0xff203044 : theme==2 ? 0xfffff5df : Color.WHITE;
        accent = dark ? 0xff76e2cd : 0xff00675e;
        root = column();
        root.setPadding(dp(16),dp(12),dp(16),dp(12));
        root.setBackgroundColor(bg);
        root.setFitsSystemWindows(true);
        getWindow().getDecorView().setSystemUiVisibility(dark ? 0 :
            View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        setContentView(root);
    }

    LinearLayout column() {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        return box;
    }

    LinearLayout row(LinearLayout parent) {
        LinearLayout r = new LinearLayout(this);
        r.setGravity(Gravity.CENTER_VERTICAL);
        parent.addView(r,-1,-2);
        return r;
    }

    TextView label(LinearLayout parent, String text, int sp, int color) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setTextSize(sp);
        view.setTextColor(color);
        view.setPadding(dp(4),dp(4),dp(4),dp(4));
        parent.addView(view);
        return view;
    }

    void rounded(View view, int color) {
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(color);
        shape.setCornerRadius(dp(16));
        view.setBackground(shape);
    }

    void stretch(View v) { v.setLayoutParams(new LinearLayout.LayoutParams(0,-2,1)); }

    TextView button(LinearLayout parent, String title, Runnable action) {
        TextView v = label(parent,title,15,accent);
        v.setMinHeight(dp(48));
        v.setGravity(Gravity.CENTER);
        v.setTypeface(Typeface.DEFAULT_BOLD);
        v.setOnClickListener(x -> action.run());
        v.setFocusable(true);
        stretch(v);
        return v;
    }

    void primary(TextView v) {
        rounded(v,accent);
        v.setTextColor(bg);
    }

    LinearLayout list() {
        ScrollView scroll = new ScrollView(this);
        root.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        LinearLayout content = column();
        scroll.addView(content);
        return content;
    }

    String duration(long ms) {
        long minutes = ms / 60000;
        return minutes > 59 ? minutes/60+"h "+minutes%60+"m" :
            minutes > 0 ? minutes+" min" : ms/1000+" sec";
    }

    void library() {
        stop();
        disconnectReader();
        id = null;
        words = null;
        screen();
        LinearLayout bar = row(root);
        label(bar,"TempoRead",24,ink);
        button(bar,"Settings",this::settings);
        List<String> books = new ArrayList<>(prefs.getStringSet("books",Collections.emptySet()));
        books.sort((a,b)->Long.compare(prefs.getLong(b+"date",0),prefs.getLong(a+"date",0)));
        long total = 0, time = 0;
        for (String key: books) {
            total += prefs.getInt(key+"seen",0);
            time += prefs.getLong(key+"ms",0);
        }
        label(root,"YOUR LIBRARY   /   "+books.size(),13,accent);
        label(root,String.format(Locale.getDefault(),"%,d words   ·   %s   ·   %d avg WPM",
            total,duration(time),time==0 ? 0 : total*60000/time),15,muted);
        LinearLayout shelf = list();
        if (books.isEmpty()) {
            shelf.setGravity(Gravity.CENTER);
            shelf.setPadding(dp(16),dp(56),dp(16),0);
            label(shelf,"Read at your pace",25,ink).setTypeface(Typeface.SERIF);
            label(shelf,"Import a book or try a short passage. Your library and progress stay on this phone.",17,muted)
                .setGravity(Gravity.CENTER);
            if (!busy) button(row(shelf),"Try a sample",()->{
                Books b = new Books();
                b.title = "The morning ferry";
                b.text = "The ferry left before sunrise. From the upper deck, Mara watched the windows along the shore wink out one by one. She opened the book her brother had given her. Between the first two pages lay a ticket for this very boat, dated thirty years ago. On the back, in a familiar hand, someone had written a single line. Look east when the bell rings.";
                saveBook(b);
            });
        }
        for (String key: books) {
            LinearLayout item = column();
            rounded(item,card);
            item.setPadding(dp(12),dp(10),dp(12),dp(10));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1,-2);
            lp.setMargins(0,dp(12),0,0);
            shelf.addView(item,lp);
            int count = prefs.getInt(key+"count",1), at = prefs.getInt(key+"pos",0);
            int pages = prefs.getInt(key+"pages",0);
            int read = prefs.getInt(key+"seen",0);
            long ms = prefs.getLong(key+"ms",0);
            LinearLayout heading = row(item);
            Bitmap cover = images.bitmap(key + "-cover", 192);
            if (cover != null) {
                ImageView thumbnail = new ImageView(this);
                thumbnail.setImageBitmap(cover);
                thumbnail.setScaleType(ImageView.ScaleType.FIT_CENTER);
                thumbnail.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
                heading.addView(thumbnail, dp(60), dp(88));
            }
            TextView bookTitle = label(heading,prefs.getString(key,""),22,ink);
            bookTitle.setTypeface(Typeface.SERIF,Typeface.BOLD);
            stretch(bookTitle);
            String by = prefs.getString(key+"author","");
            if (!by.isEmpty()) label(item,by,15,muted);
            label(item,(at==count ? "Finished" : at*100L/count+"%   ·   "+duration((count-at)*60000L/wpm)+" left")
                +"   ·   "+count+" words",15,accent);
            label(item,read+" read   ·   "+duration(ms)+"   ·   "+(ms==0 ? 0 : read*60000L/ms)+" avg WPM",14,muted);
            label(item,pages>0 ? "Page ≈ "+Math.min(pages,1+at*(long)pages/count)+" of "+pages :
                "Estimated page "+Math.min((count+249)/250,at/250+1)+" of "+(count+249)/250,14,muted);
            item.setOnClickListener(v->open(key));
            item.setOnLongClickListener(v->{
                new AlertDialog.Builder(this).setTitle("Delete book and progress?")
                    .setMessage(prefs.getString(key,"")).setNegativeButton("Cancel",null)
                    .setPositiveButton("Delete",(d,i)->{
                        Set<String> all = new HashSet<>(books);
                        all.remove(key);
                        SharedPreferences.Editor edit = prefs.edit().putStringSet("books",all);
                        for (String k:prefs.getAll().keySet()) if (k.startsWith(key)) edit.remove(k);
                        edit.apply();
                        deleteFile(key);
                        images.delete(key);
                        library();
                    }).show();
                return true;
            });
        }
        label(root,busy ? "Processing book…" : books.isEmpty() ? "EPUB   ·   MOBI   ·   PDF   ·   TXT" :
            "Tap to read. Hold a book to delete it.",13,muted).setGravity(Gravity.CENTER);
        primary(button(row(root),"Find book in Files",()->{
            if (busy) return;
            Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*")
                .putExtra(DocumentsContract.EXTRA_INITIAL_URI,
                    DocumentsContract.buildDocumentUri("com.android.providers.downloads.documents", "downloads"));
            startActivityForResult(picker, OPEN_BOOK);
        }));
    }

    protected void onActivityResult(int request,int result,Intent data) {
        super.onActivityResult(request,result,data);
        if (request == SAVE_ANNOTATIONS || request == OPEN_ANNOTATIONS) {
            String book = backupBook;
            backupBook = null;
            if (book != null && result == RESULT_OK && data != null && data.getData() != null)
                transferAnnotations(book, data.getData(), request == SAVE_ANNOTATIONS);
            return;
        }
        if (request!=OPEN_BOOK || result!=RESULT_OK || data==null || data.getData()==null) return;
        Uri uri = data.getData();
        busy=true;
        library();
        IO.execute(()->{
            try {
                String name = uri.getLastPathSegment();
                try (Cursor c=getContentResolver().query(uri,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)) {
                    if (c!=null && c.moveToFirst()) name=c.getString(0);
                }
                File file=File.createTempFile("book",".tmp",getCacheDir());
                try {
                    try (InputStream in=getContentResolver().openInputStream(uri);
                         OutputStream out=new FileOutputStream(file)) {
                        byte[] block=new byte[32768];
                        int n,total=0;
                        while ((n=in.read(block))!=-1) {
                            total+=n;
                            Books.check(total<=100*1024*1024);
                            out.write(block,0,n);
                        }
                    }
                    saveBook(Books.read(file,name));
                } finally { file.delete(); }
            } catch (Exception e) { failure(e); }
        });
    }

    void failure(Exception e) {
        runOnUiThread(()->{
            busy=false;
            if (isDestroyed()) return;
            library();
            new AlertDialog.Builder(this).setTitle("Couldn’t open book")
                .setMessage(e instanceof IOException ? e.getMessage() : "Check the file format and try again.")
                .setPositiveButton("OK",null).show();
        });
    }

    void saveBook(Books b) {
        String key=UUID.randomUUID().toString();
        try {
            int count=1;
            for (int i=0;i<b.text.length();i++) if (b.text.charAt(i)==' ') count++;
            Books.check(count<=600000);
            Files.write(getFileStreamPath(key).toPath(),b.text.getBytes("UTF-8"));
            images.save(key, b);
            Set<String> all=new HashSet<>(prefs.getStringSet("books",Collections.emptySet()));
            all.add(key);
            prefs.edit().putStringSet("books",all).putString(key,b.title).putString(key+"author",b.author)
                .putInt(key+"count",count).putInt(key+"pages",b.pages)
                .putLong(key+"date",System.currentTimeMillis()).apply();
            runOnUiThread(()->{
                busy=false;
                if (!isDestroyed()) open(key);
            });
        } catch (IOException e) {
            deleteFile(key);
            images.delete(key);
            failure(e);
        }
    }

    void open(String key) {
        if (busy) return;
        busy=true;
        IO.execute(()->{
            try {
                String[] tokens=new String(Files.readAllBytes(getFileStreamPath(key).toPath()),"UTF-8").split(" ");
                runOnUiThread(()->{
                    busy=false;
                    if (isDestroyed() || isFinishing()) return;
                    if (narration!=null && key.equals(narration.book)) {
                        id=key;
                        words=narration.words;
                        copyProgress();
                        reader();
                        return;
                    }
                    words=tokens;
                    id=key;
                    pos=prefs.getInt(id+"pos",0);
                    seen=prefs.getInt(id+"seen",0);
                    elapsed=prefs.getLong(id+"ms",0);
                    reader();
                });
            } catch (IOException e) { failure(e); }
        });
    }

    void settings() {
        stop();
        String[] options={"Appearance  ·  "+THEMES[prefs.getInt("theme",0)],"Text size  ·  "+size+" sp",
            "Punctuation pauses  ·  "+(prefs.getBoolean("pace",true)?"On":"Off")};
        new AlertDialog.Builder(this).setTitle("Settings").setItems(options,(d,i)->{
            if (i==0) new AlertDialog.Builder(this).setItems(THEMES,(a,n)->{
                prefs.edit().putInt("theme",n).apply();
                refresh();
            }).show();
            if (i==1) new AlertDialog.Builder(this).setItems(new String[]{"16","18","20","22","24","28","32","36"},(a,n)->{
                size=new int[]{16,18,20,22,24,28,32,36}[n];
                prefs.edit().putInt("size",size).apply();
                refresh();
            }).show();
            if (i==2) {
                prefs.edit().putBoolean("pace",!prefs.getBoolean("pace",true)).apply();
                settings();
            }
        }).show();
    }

    void refresh() { if (id==null) library(); else reader(); }

    void reader() {
        start=SystemClock.elapsedRealtime();
        illustrations = images.load(id);
        annotations = ReaderAnnotations.load(prefs, id, words.length);
        screen();
        LinearLayout top=row(root);
        button(top,"‹ Library",this::library);
        TextView title=label(top,prefs.getString(id,""),15,ink);
        title.setSingleLine();
        title.setEllipsize(TextUtils.TruncateAt.END);
        stretch(title);
        button(top,"Notes",this::showAnnotations);
        button(top,"Settings",()->{if (mode==LISTEN) listenSettings(); else settings();});
        LinearLayout modes=row(root);
        rounded(modes,card);
        for (int i=0;i<MODES.length;i++) {
            final int choice=i;
            TextView v=button(modes,MODES[i],()->{
                stop();
                if (mode==LISTEN && choice!=LISTEN) disconnectReader();
                mode=choice;
                prefs.edit().putInt("mode",mode).apply();
                reader();
            });
            v.setTextSize(14);
            if (i==mode) primary(v);
        }
        viewport=new ScrollView(this);
        viewport.setFillViewport(true);
        root.addView(viewport,new LinearLayout.LayoutParams(-1,0,1));
        passage=new TextView(this);
        passage.setTextSize(mode==1 ? size*1.65f : size);
        passage.setTextColor(ink);
        passage.setPadding(dp(6),dp(8),dp(6),dp(8));
        passage.setLineSpacing(0,1.2f);
        passage.setTypeface(mode==0 ? Typeface.SERIF : Typeface.DEFAULT);
        passage.setGravity(mode==0 || (mode==2 || mode==LISTEN) ? Gravity.START : Gravity.CENTER);
        if (mode==1) {
            passage.setMaxLines(1);
            passage.setAutoSizeTextTypeUniformWithConfiguration(9,(int)(size*1.65),1,2);
        }
        viewport.addView(passage);
        if (mode == 0) {
            passage.setTextIsSelectable(true);
            passage.setCustomSelectionActionModeCallback(selectionActions());
        } else {
            passage.setOnClickListener(v -> toggle());
        }
        if (mode == LISTEN) {
            passage.setOnTouchListener((view, event) -> {
                if (event.getActionMasked() == MotionEvent.ACTION_DOWN)
                    touchWord = wordAt(passage.getOffsetForPosition(event.getX(), event.getY()));
                return false;
            });
            passage.setOnLongClickListener(view -> { listenFrom(touchWord); return true; });
        }
        status=label(root,"",14,muted);
        status.setGravity(Gravity.CENTER);
        progress=new SeekBar(this);
        progress.setMax(words.length);
        progress.setContentDescription("Book position");
        progress.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar v){stop();}
            public void onStopTrackingTouch(SeekBar v){persist();if (mode==LISTEN) connectReader();}
            public void onProgressChanged(SeekBar v,int value,boolean user){
                if (user) {pos=value; render();}
            }
        });
        root.addView(progress,-1,dp(40));
        LinearLayout controls=row(root);
        button(controls,mode==LISTEN ? "Replay sentence" : mode==0 ? "Previous" : "−10",
            () -> stepReader(false));
        play=button(controls,"Play",this::toggle);
        primary(play);
        button(controls,mode==LISTEN ? "Next sentence" : mode==0 ? "Next" : "+10",
            () -> stepReader(true));
        if (mode==LISTEN) {
            LinearLayout options=row(root);
            button(options,"Voice",this::listenSettings);
            speed=button(options,"Rate",this::chooseSpeechRate);
            timerButton=button(options,"Sleep",this::chooseTimer);
            connectReader();
        } else if (mode!=0) {
            LinearLayout rates=row(root);
            button(rates,"−",()->rate(wpm-10));
            speed=button(rates,wpm+" WPM",this::chooseRate);
            button(rates,"+",()->rate(wpm+10));
        }
        pageSize=Math.max(15,Math.min(120,36000/(size*size)));
        render();
    }

    void chooseRate() {
        stop();
        SeekBar slider=new SeekBar(this);
        slider.setMax(199);
        slider.setProgress(wpm/10-1);
        AlertDialog dialog=new AlertDialog.Builder(this).setTitle(wpm+" WPM").setView(slider)
            .setPositiveButton("Done",null).create();
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar v){}
            public void onStopTrackingTouch(SeekBar v){}
            public void onProgressChanged(SeekBar v,int n,boolean user){
                rate((n+1)*10);
                dialog.setTitle(wpm+" WPM");
            }
        });
        dialog.show();
    }

    void rate(int value) {
        wpm=Math.min(2000,Math.max(10,value));
        prefs.edit().putInt("wpm",wpm).apply();
        speed.setText(wpm+" WPM");
        render();
    }

    int step() { return Math.min(words.length-pos,mode==0?pageSize:mode==3?3:1); }

    void render() {
        progress.setProgress(pos);
        status.setText((pos*100L/words.length)+"%   ·   "+pos+" / "+words.length+
            "   ·   "+duration((words.length-pos)*60000L/wpm)+" left");
        play.setText(pos==words.length?"Restart":mode==0?"Read on":playing?"Pause":"Play");
        if (mode==LISTEN) {
            play.setText(pos==words.length?"Restart":narration!=null && narration.running?"Pause":"Play");
            speed.setText(prefs.getFloat("speechRate",1f)+"×");
            timerButton.setText("Sleep · "+timerLabel());
            status.setText(pos*100L/words.length+"%   ·   "+pos+" / "+words.length+" words");
        }
        viewport.scrollTo(0,0);
        if (pos==words.length) {
            wordOffsets = new int[0];
            passage.setText("Finished");
            return;
        }
        int from=(mode==2 || mode==LISTEN)?Math.max(0,pos-12):pos;
        int end=(mode==2 || mode==LISTEN)?Math.min(words.length,pos+24):pos+step();
        SpannableStringBuilder s=new SpannableStringBuilder();
        firstVisibleWord = from;
        wordOffsets = new int[end - from];
        boolean showImages = mode == 0 || mode == 2 || mode == LISTEN;
        for (int i=from;i<end;i++) {
            if (i>from) s.append(" ");
            if (showImages) appendImages(s, i);
            int begin=s.length();
            wordOffsets[i - from] = begin;
            String word=words[i];
            s.append(word);
            if (i==pos && (mode==1 || (mode==2 || mode==LISTEN))) {
                int count=word.codePointCount(0,word.length());
                int focus=(mode==2 || mode==LISTEN)?0:Math.min(4,(count+1)/4);
                int a=begin+word.offsetByCodePoints(0,focus);
                int b=(mode==2 || mode==LISTEN)?s.length():begin+word.offsetByCodePoints(0,focus+1);
                s.setSpan(new ForegroundColorSpan((mode==2 || mode==LISTEN)?bg:accent),a,b,33);
                s.setSpan(new StyleSpan(Typeface.BOLD),a,b,33);
                if ((mode==2 || mode==LISTEN)) s.setSpan(new BackgroundColorSpan(accent),a,b,33);
            }
        }
        if (showImages && end == words.length) appendImages(s, end);
        for (ReaderAnnotations.Entry entry : annotations) {
            if (entry.kind.equals("Bookmark") || entry.last < from || entry.first >= end) continue;
            int start = wordOffsets[Math.max(from, entry.first) - from];
            int tail = Math.min(end - 1, entry.last);
            int finish = wordOffsets[tail - from] + words[tail].length();
            if (pos < entry.first || pos > entry.last || mode == 0)
                s.setSpan(new BackgroundColorSpan((bg == 0xff101923) ? 0xff614e2f : 0xffffdf87), start, finish, 33);
            else {
                int focus = wordOffsets[pos - from];
                if (focus > start) s.setSpan(new BackgroundColorSpan((bg == 0xff101923) ? 0xff614e2f : 0xffffdf87), start, focus, 33);
                int after = focus + words[pos].length();
                if (after < finish) s.setSpan(new BackgroundColorSpan((bg == 0xff101923) ? 0xff614e2f : 0xffffdf87), after, finish, 33);
            }
        }
        passage.setText(s);
        if ((mode==2 || mode==LISTEN)) {
            final int index = wordOffsets[pos - from];
            passage.post(()->{
                Layout layout=passage.getLayout();
                if ((mode==2 || mode==LISTEN) && layout!=null) {
                    int line=layout.getLineForOffset(Math.min(index,passage.length()));
                    viewport.scrollTo(0,Math.max(0,layout.getLineTop(line)-viewport.getHeight()/3));
                }
            });
        }
    }

    private void appendImages(SpannableStringBuilder text, int word) {
        List<ReaderImages.Asset> items = illustrations.get(word);
        if (items == null) return;
        for (ReaderImages.Asset item : items) {
            Bitmap image = images.bitmap(item.file, 800);
            if (image == null) {
                if (!item.alt.isEmpty()) text.append("\n").append(item.alt).append("\n");
                continue;
            }
            int maxWidth = getResources().getDisplayMetrics().widthPixels - dp(52);
            float scale = Math.min(1f, Math.min(maxWidth / (float) image.getWidth(), dp(240) / (float) image.getHeight()));
            BitmapDrawable drawable = new BitmapDrawable(getResources(), image);
            drawable.setBounds(0, 0, Math.max(1, Math.round(image.getWidth() * scale)),
                Math.max(1, Math.round(image.getHeight() * scale)));
            text.append("\n");
            int start = text.length();
            text.append("\uFFFC");
            ImageSpan span = new ImageSpan(drawable);
            if (Build.VERSION.SDK_INT >= 30)
                span.setContentDescription(item.alt.isEmpty() ? "Book illustration" : item.alt);
            text.setSpan(span, start, start + 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            text.append("\n");
        }
    }

    private int wordAt(int offset) {
        if (wordOffsets.length == 0) return Math.max(0, Math.min(pos, words.length - 1));
        int found = Arrays.binarySearch(wordOffsets, offset);
        return firstVisibleWord + (found >= 0 ? found : Math.max(0, -found - 2));
    }

    private void listenFrom(int word) {
        if (narration == null || word < 0 || word >= words.length) return;
        if (mode != LISTEN) {
            stop();
            pos = word;
            persist();
            mode = LISTEN;
            prefs.edit().putInt("mode", LISTEN).apply();
            reader();
        } else {
            connectReader();
        }
        narration.seekTo(word, true);
    }

    private void stepReader(boolean forward) {
        if (mode == LISTEN) {
            if (narration != null) {
                connectReader();
                narration.skipSentence(forward);
            }
        } else {
            jump((forward ? 1 : -1) * (mode == 0 ? pageSize : 10));
        }
    }

    private ActionMode.Callback selectionActions() {
        return new ActionMode.Callback() {
            public boolean onCreateActionMode(ActionMode action, Menu menu) {
                menu.add(0, 100, 0, "Listen here");
                menu.add(0, 101, 1, "Highlight");
                menu.add(0, 102, 2, "Add note");
                return true;
            }
            public boolean onPrepareActionMode(ActionMode action, Menu menu) { return false; }
            public boolean onActionItemClicked(ActionMode action, MenuItem item) {
                int selectionStart = passage.getSelectionStart(), selectionEnd = passage.getSelectionEnd();
                if (item.getItemId() < 100 || item.getItemId() > 102 || selectionStart < 0 || selectionEnd < 0)
                    return false;
                int first = wordAt(Math.min(selectionStart, selectionEnd));
                int last = wordAt(Math.max(selectionStart, selectionEnd) - 1);
                action.finish();
                switch (item.getItemId()) {
                    case 100: listenFrom(first); break;
                    case 101: addAnnotation("Highlight", first, last, ""); break;
                    case 102: writeNote(first, last); break;
                }
                return true;
            }
            public void onDestroyActionMode(ActionMode action) {}
        };
    }

    private void addAnnotation(String kind, int first, int last, String note) {
        int excerptEnd = Math.min(last + 1, first + 80);
        String excerpt = String.join(" ", Arrays.copyOfRange(words, first, excerptEnd));
        if (excerptEnd <= last) excerpt += "…";
        List<ReaderAnnotations.Entry> updated = new ArrayList<>(annotations);
        updated.add(new ReaderAnnotations.Entry(UUID.randomUUID().toString(), kind, first, last, excerpt, note));
        saveAnnotations(updated);
    }

    private void saveAnnotations(List<ReaderAnnotations.Entry> updated) {
        try {
            ReaderAnnotations.save(prefs, id, updated);
            annotations = updated;
            render();
        } catch (org.json.JSONException error) {
            annotationMessage(error.getMessage());
        }
    }

    private void writeNote(int first, int last) {
        EditText input = new EditText(this);
        input.setHint("Your note");
        input.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE);
        input.setFilters(new InputFilter[]{new InputFilter.LengthFilter(8000)});
        new AlertDialog.Builder(this).setTitle("Add note").setView(input)
            .setNegativeButton("Cancel", null).setPositiveButton("Save", (dialog, which) -> {
                String note = input.getText().toString().trim();
                if (!note.isEmpty()) addAnnotation("Note", first, last, note);
            }).show();
    }

    private void showAnnotations() {
        stop();
        int at = Math.min(pos, words.length - 1);
        List<ReaderAnnotations.Entry> items = new ArrayList<>(annotations);
        items.sort(Comparator.comparingInt(entry -> entry.first));
        String[] actions = {"Bookmark this location", "Add note here", "Share all highlights and notes",
            "Save annotation backup", "Restore annotation backup"};
        String[] labels = Arrays.copyOf(actions, actions.length + items.size());
        for (int i = 0; i < items.size(); i++) labels[actions.length + i] = items.get(i).summary();
        new AlertDialog.Builder(this).setTitle("Bookmarks, highlights and notes").setItems(labels, (dialog, index) -> {
            switch (index) {
                case 0: addAnnotation("Bookmark", at, at, ""); break;
                case 1: writeNote(at, at); break;
                case 2: shareAnnotations(); break;
                case 3: annotationPicker(true); break;
                case 4: annotationPicker(false); break;
                default: openAnnotation(items.get(index - actions.length)); break;
            }
        }).setNegativeButton("Close", null).show();
    }

    private void openAnnotation(ReaderAnnotations.Entry entry) {
        new AlertDialog.Builder(this).setTitle(entry.kind)
            .setMessage(entry.excerpt + (entry.note.isEmpty() ? "" : "\n\n" + entry.note))
            .setPositiveButton("Go to text", (dialog, index) -> {
                pos = entry.first;
                persist();
                if (mode == LISTEN) connectReader();
                render();
            })
            .setNegativeButton("Close", null)
            .setNeutralButton("Delete", (dialog, index) -> {
                List<ReaderAnnotations.Entry> updated = new ArrayList<>(annotations);
                updated.remove(entry);
                saveAnnotations(updated);
            }).show();
    }

    private void shareAnnotations() {
        List<String> text = new ArrayList<>();
        annotations.stream().filter(entry -> !entry.kind.equals("Bookmark"))
            .sorted(Comparator.comparingInt(entry -> entry.first))
            .forEach(entry -> text.add(entry.summary()));
        if (text.isEmpty()) { annotationMessage("There are no highlights or notes to share."); return; }
        String title = prefs.getString(id, "TempoRead");
        Intent share = new Intent(Intent.ACTION_SEND).setType("text/plain")
            .putExtra(Intent.EXTRA_SUBJECT, title)
            .putExtra(Intent.EXTRA_TEXT, title + "\n\n" + String.join("\n\n", text));
        startActivity(Intent.createChooser(share, "Share highlights and notes"));
    }

    private void annotationPicker(boolean save) {
        backupBook = id;
        Intent picker = new Intent(save ? Intent.ACTION_CREATE_DOCUMENT : Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE).setType(save ? "application/json" : "*/*");
        if (save) picker.putExtra(Intent.EXTRA_TITLE, "TempoRead-annotations.json");
        startActivityForResult(picker, save ? SAVE_ANNOTATIONS : OPEN_ANNOTATIONS);
    }

    private void transferAnnotations(String book, Uri uri, boolean save) {
        IO.execute(() -> {
            try {
                byte[] bookText = Files.readAllBytes(getFileStreamPath(book).toPath());
                int count = prefs.getInt(book + "count", 0);
                List<ReaderAnnotations.Entry> entries = ReaderAnnotations.load(prefs, book, count);
                if (save) {
                    byte[] json = ReaderAnnotations.backup(bookText, entries).toString(2)
                        .getBytes(java.nio.charset.StandardCharsets.UTF_8);
                    try (OutputStream output = getContentResolver().openOutputStream(uri, "wt")) {
                        if (output == null) throw new IOException("Could not open the destination.");
                        output.write(json);
                    }
                    runOnUiThread(() -> annotationMessage("Annotation backup saved."));
                } else {
                    String backup;
                    try (InputStream input = getContentResolver().openInputStream(uri)) {
                        if (input == null) throw new IOException("Could not read the backup.");
                        backup = new String(Books.bytes(input, 8 * 1024 * 1024), java.nio.charset.StandardCharsets.UTF_8);
                    }
                    runOnUiThread(() -> {
                        if (isDestroyed()) return;
                        try {
                            if (!prefs.getStringSet("books", Collections.emptySet()).contains(book))
                                throw new org.json.JSONException("This book is no longer in the library.");
                            List<ReaderAnnotations.Entry> updated = ReaderAnnotations.restore(backup, bookText, count,
                                ReaderAnnotations.load(prefs, book, count));
                            ReaderAnnotations.save(prefs, book, updated);
                            if (book.equals(id)) { annotations = updated; render(); }
                            annotationMessage("Annotation backup restored.");
                        } catch (org.json.JSONException error) { annotationMessage(error.getMessage()); }
                    });
                }
            } catch (IOException | org.json.JSONException error) {
                runOnUiThread(() -> annotationMessage(error.getMessage()));
            }
        });
    }

    private void annotationMessage(String message) {
        if (!isDestroyed() && !isFinishing()) Toast.makeText(this, message, Toast.LENGTH_LONG).show();
    }


    void jump(int n) {
        stop();
        int next=Math.min(words.length,Math.max(0,pos+n));
        if (mode==0 && next>pos) seen+=next-pos;
        pos=next;
        persist();
        if (mode==LISTEN) connectReader();
        render();
    }

    void toggle() {
        if (playing) {stop();return;}
        if (pos==words.length) {jump(-pos);return;}
        if (mode==LISTEN) {
            if (narration==null) return;
            if (narration.running) narration.pause();
            else { connectReader(); narration.play(false); }
            return;
        }
        if (mode==0) {jump(pageSize);return;}
        playing=true;
        start=SystemClock.elapsedRealtime();
        viewport.setKeepScreenOn(true);
        render();
        schedule();
    }

    void schedule() {
        int n=step();
        String last=words[pos+n-1];
        double factor=1;
        if (prefs.getBoolean("pace",true)) {
            if (last.matches(".*[.!?…][’”\\\"]?")) factor=1.75;
            else if (last.matches(".*[:;]")) factor=1.4;
            else if (last.endsWith(",")) factor=1.2;
            else if (last.length()>9) factor=1.12;
        }
        clock.postDelayed(()->{
            pos+=n;
            seen+=n;
            if (pos==words.length) stop();
            else {
                if (seen%30==0) persist();
                render();
                schedule();
            }
        },Math.round(60000.0*(n-1+factor)/wpm));
    }

    void persist() {
        if (id==null) return;
        long now=SystemClock.elapsedRealtime();
        if (playing || (mode==0 && active && pos<words.length)) elapsed+=now-start;
        start=now;
        prefs.edit().putInt(id+"pos",pos).putInt(id+"seen",seen).putLong(id+"ms",elapsed)
            .putLong(id+"date",System.currentTimeMillis()).apply();
    }

    void stop() {
        if (mode==LISTEN && narration!=null && narration.observer==updateSpeech) narration.pause();
        clock.removeCallbacksAndMessages(null);
        persist();
        playing=false;
        if (id!=null) {
            viewport.setKeepScreenOn(false);
            render();
        }
    }

    protected void onSaveInstanceState(Bundle state) {
        state.putString("book",id);
        state.putString("backupBook", backupBook);
        super.onSaveInstanceState(state);
    }

    protected void onResume() {
        super.onResume();
        active=true;
        start=SystemClock.elapsedRealtime();
        if (id==null && !busy) library();
        else if (mode==LISTEN) updateSpeech.run();
    }

    protected void onPause() {
        if (mode!=LISTEN) stop();
        else if (narration!=null && narration.preview) narration.pause();
        active=false;
        super.onPause();
    }

    protected void onDestroy() {
        if (narration!=null && narration.observer==updateSpeech) narration.observer=null;
        if (bound) unbindService(connection);
        super.onDestroy();
    }
    public void onBackPressed() {if (id!=null) library(); else super.onBackPressed();}
}
