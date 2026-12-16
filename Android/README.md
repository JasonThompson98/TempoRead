# TempoRead for Android phones

Download the signed APK from the [Android release](https://github.com/JasonThompson98/TempoRead/releases/tag/android-v0.1.3) on Android 8 or later. Open it and allow installation from the downloader if prompted. You can turn that permission off afterward.

Try the sample or import an EPUB, DRM-free PalmDOC/MOBI, text-based PDF or UTF-8 TXT. Use **Find book in Files** to open Downloads and search with the Android file picker. Tap a book to resume. Hold its library card to delete it. The app keeps extracted text, settings and statistics in private local storage. Uninstalling clears those files. There is no sync with iOS.

- **Book** advances manually by a block of text. Scroll within the block as needed.
- **Word** highlights a focal letter. **Guide** highlights the current word in context. **Phrase** advances three words at a time.
- **Listen** uses the Android speech engine. Tap Play to narrate from the current word. Voice offers installed offline voices and a preview that leaves your position unchanged. Tap the rate to choose 0.6× through 2× or Sleep to pause after 5–60 minutes. If no suitable voice appears, install offline voice data in Android text-to-speech settings.
- Lock the phone or switch apps to keep listening. Media controls support pause, resume, sentence replay and next-sentence navigation. Returning to the library ends the session. Highlighting follows speech timing when supplied by the engine. Other engines advance by short passages and may repeat the current passage on resume.
- Select text in Book and choose **Listen here**, **Highlight**, or **Add note**. In Listen, hold a visible word to start there. Open **Notes** to bookmark, revisit, share all highlights and notes, or save and restore an annotation backup. Android’s document picker can save to Google Drive when its provider is available. Backups merge into the same edition.
- Tap the passage to play or pause in timed modes. Tap WPM for a slider from 10 to 2000. Adjust in steps of 10.
- Settings include paper, sepia, night and system themes, text size and punctuation pauses.

Page positions and time remaining are estimates. New EPUB imports preserve embedded raster illustrations and declared or named covers. Text-based PDFs use the first page as the cover. Reimport older EPUBs to extract images from the original file. Scans require OCR. Encrypted books and advanced Kindle compression are unsupported. Imports are limited to 100 MiB per file, about 6 million text characters and 600,000 words, with additional decompression limits for EPUBs.

## Development

Open this directory in Android Studio or use JDK 17, Android SDK platform 35 and build tools 35.0.0 with ANDROID_HOME set. Run the following from this directory (use gradlew.bat on Windows).

```sh
./gradlew testDebugUnitTest lintDebug assembleRelease
```

The tests use Robolectric on API 26 and 35. The unsigned APK is in build/outputs/apk/release. Use Android SDK apksigner with the original private signing key to sign updates, increase versionCode, and verify the signed APK before publishing. Keep signing material out of Git. Use android-v* tags to keep Android releases separate from the iOS workflow.

Text extraction uses [jsoup](https://jsoup.org/) and [PdfBox-Android](https://github.com/TomRoush/PdfBox-Android).
