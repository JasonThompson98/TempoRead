package com.local.temporead;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.util.LruCache;
import org.json.*;
import java.io.*;
import java.nio.file.Files;
import java.util.*;

final class ReaderImages {
    static final class Asset {
        final String file, alt;
        Asset(String file, String alt) { this.file = file; this.alt = alt; }
    }

    private final Context context;
    private final LruCache<String, Bitmap> cache = new LruCache<String, Bitmap>(8 * 1024 * 1024) {
        @Override protected int sizeOf(String key, Bitmap bitmap) { return bitmap.getByteCount(); }
    };

    ReaderImages(Context context) { this.context = context; }

    void save(String book, Books parsed) throws IOException {
        if (parsed.cover != null) write(book + "-cover", parsed.cover);
        if (parsed.illustrations.isEmpty()) return;
        JSONArray index = new JSONArray();
        try {
            Map<byte[], String> files = new IdentityHashMap<>();
            for (Books.Illustration image : parsed.illustrations) {
                String asset = files.get(image.data);
                if (asset == null) {
                    asset = book + "-image-" + files.size();
                    write(asset, image.data);
                    files.put(image.data, asset);
                }
                index.put(new JSONObject().put("word", image.word).put("file", asset).put("alt", image.alt));
            }
            write(book + "-images", index.toString().getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (JSONException e) {
            throw new IOException("Could not save illustrations.", e);
        }
    }

    NavigableMap<Integer, List<Asset>> load(String book) {
        NavigableMap<Integer, List<Asset>> images = new TreeMap<>();
        try {
            JSONArray index = new JSONArray(new String(
                Files.readAllBytes(context.getFileStreamPath(book + "-images").toPath()),
                java.nio.charset.StandardCharsets.UTF_8));
            for (int i = 0; i < index.length(); i++) {
                JSONObject entry = index.getJSONObject(i);
                images.computeIfAbsent(entry.getInt("word"), word -> new ArrayList<>())
                    .add(new Asset(entry.getString("file"), entry.optString("alt")));
            }
        } catch (IOException | JSONException ignored) {
            return new TreeMap<>();
        }
        return images;
    }

    Bitmap bitmap(String file, int maxPixels) {
        String key = file + ":" + maxPixels;
        Bitmap cached = cache.get(key);
        if (cached != null) return cached;
        String path = context.getFileStreamPath(file).getPath();
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(path, options);
        if (options.outWidth <= 0 || options.outHeight <= 0) return null;
        options.inSampleSize = 1;
        while (Math.max(options.outWidth, options.outHeight) / options.inSampleSize > maxPixels * 2)
            options.inSampleSize *= 2;
        options.inJustDecodeBounds = false;
        Bitmap bitmap = BitmapFactory.decodeFile(path, options);
        if (bitmap != null) cache.put(key, bitmap);
        return bitmap;
    }

    void delete(String book) {
        for (String name : context.fileList())
            if (name.startsWith(book + "-")) context.deleteFile(name);
        for (String key : cache.snapshot().keySet())
            if (key.startsWith(book + "-")) cache.remove(key);
    }

    private void write(String file, byte[] data) throws IOException {
        Files.write(context.getFileStreamPath(file).toPath(), data);
    }
}
