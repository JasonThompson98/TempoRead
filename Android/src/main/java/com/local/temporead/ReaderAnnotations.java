package com.local.temporead;

import android.content.SharedPreferences;
import org.json.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.*;

final class ReaderAnnotations {
    static final class Entry {
        final String id, kind, excerpt, note;
        final int first, last;

        Entry(String id, String kind, int first, int last, String excerpt, String note) {
            this.id = id;
            this.kind = kind;
            this.first = first;
            this.last = last;
            this.excerpt = excerpt;
            this.note = note;
        }

        JSONObject json() throws JSONException {
            return new JSONObject().put("id", id).put("kind", kind).put("first", first)
                .put("last", last).put("excerpt", excerpt).put("note", note);
        }

        static Entry read(JSONObject value, int count) throws JSONException {
            String id = value.getString("id");
            String kind = value.getString("kind");
            int first = value.getInt("first"), last = value.getInt("last");
            if (id.isEmpty() || !Arrays.asList("Bookmark", "Highlight", "Note").contains(kind) ||
                first < 0 || last < first || last >= count) throw new JSONException("Invalid annotation.");
            return new Entry(id, kind, first, last, value.getString("excerpt"), value.optString("note", ""));
        }

        String summary() { return kind + "\n" + excerpt + (note.isEmpty() ? "" : "\n" + note); }
    }

    static List<Entry> load(SharedPreferences prefs, String book, int count) {
        try {
            return decode(new JSONArray(prefs.getString(book + "annotations", "[]")), count);
        } catch (JSONException e) {
            return new ArrayList<>();
        }
    }

    static void save(SharedPreferences prefs, String book, List<Entry> entries) throws JSONException {
        if (!prefs.edit().putString(book + "annotations", encode(entries).toString()).commit())
            throw new JSONException("Could not save annotations.");
    }

    static JSONObject backup(byte[] bookText, List<Entry> entries) throws JSONException {
        return new JSONObject().put("version", 1).put("fingerprint", fingerprint(bookText))
            .put("entries", encode(entries));
    }

    static List<Entry> restore(String backup, byte[] bookText, int count, List<Entry> local) throws JSONException {
        JSONObject document = new JSONObject(backup);
        if (document.getInt("version") != 1 || !fingerprint(bookText).equals(document.getString("fingerprint")))
            throw new JSONException("Choose an annotation backup for this edition of the book.");
        List<Entry> restored = new ArrayList<>(local);
        Set<String> ids = new HashSet<>();
        for (Entry entry : local) ids.add(entry.id);
        for (Entry entry : decode(document.getJSONArray("entries"), count))
            if (ids.add(entry.id)) restored.add(entry);
        return restored;
    }

    private static String fingerprint(byte[] text) {
        try {
            return Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-256").digest(text));
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    private static JSONArray encode(List<Entry> entries) throws JSONException {
        JSONArray result = new JSONArray();
        for (Entry entry : entries) result.put(entry.json());
        return result;
    }

    private static List<Entry> decode(JSONArray input, int count) throws JSONException {
        List<Entry> entries = new ArrayList<>(input.length());
        for (int i = 0; i < input.length(); i++) entries.add(Entry.read(input.getJSONObject(i), count));
        return entries;
    }
}
