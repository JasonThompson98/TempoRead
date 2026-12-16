# TempoRead

TempoRead is a local-first speed-reading app for iPhone/iPad with two reading modes:

- **Single Word (RSVP):** one word at a time, with an ORP-style focal letter.
- **Guided:** surrounding text remains visible while the active word advances through the page.

## Core features

- Import **EPUB**, **DRM-free MOBI**, and **text-based PDF** files from the iOS Files picker.
- Reading speed from **10–2000 WPM**, always in **10 WPM increments**.
- Persistent book progress and local extracted text.
- Listen with on-device narration, sentence replay, and playback from selected text.
- EPUB illustrations and covers, plus first-page covers for text-based PDFs.
- Local bookmarks, highlights, and notes with batch sharing and annotation backup and restore through Files.
- Per-book metrics: average WPM, words read, pages read, percent complete, reading time, and estimated time remaining.
- Aggregate metrics across the library.
- Sentence/comma pacing pauses for more natural RSVP timing.
- Adjustable reading text size.
- No account, cloud service, analytics SDK, or server dependency.

## Known limitations

- DRM-protected Kindle/MOBI files are intentionally unsupported.
- Image-only/scanned PDFs need OCR before importing; TempoRead uses PDFKit's extractable text layer.
- EPUB layout and CSS are simplified for paced reading. Raster illustrations embedded in EPUBs are shown in the reader.
- "Pages" for EPUB/MOBI are estimated at 250 words/page. PDF page counts use the source PDF's actual page count.

## Build the IPA with GitHub Actions

You do **not** need a Mac for the GitHub build path.

1. Create a new GitHub repository.
2. Upload the entire contents of this folder to the repository root.
3. Open **Actions** → **Build TempoRead IPA**.
4. Choose **Run workflow**.
5. When the workflow finishes, open that workflow run.
6. Download the **TempoRead-IPA** artifact.
7. Unzip the artifact; it contains `TempoRead.ipa`.

The workflow creates an unsigned iPhone-device build and packages it into the standard IPA `Payload/TempoRead.app` structure.

### Optional release builds

Create and push a tag such as `v0.1.0`. The same workflow will build the IPA and attach it to a GitHub Release.

## Load with LiveContainer

1. Transfer `TempoRead.ipa` to your iPhone (Files, AirDrop, iCloud Drive, etc.).
2. Open LiveContainer.
3. Tap **+** and choose `TempoRead.ipa`.
4. Let LiveContainer import the app, then launch TempoRead from LiveContainer.

Exact signing/JIT behavior depends on the iOS and LiveContainer versions you use; consult the current LiveContainer documentation if installation behavior changes.

## Local Xcode build (optional)

If you later have access to a Mac:

```bash
brew install xcodegen
xcodegen generate
open TempoRead.xcodeproj
```

ZIPFoundation is fetched through Swift Package Manager.

## Project structure

- `TempoReadApp.swift` — app entry point.
- `LibraryStore.swift` — persistence, imports, progress updates.
- `Importers.swift` — PDF, EPUB, and DRM-free MOBI text extraction.
- `ReaderEngine.swift` — timing, speed, pacing, progress metrics.
- `ReaderView.swift` — RSVP/guided reading UI.
- `LibraryView.swift` / `StatsView.swift` — library and metrics UI.
- `.github/workflows/build-ipa.yml` — GitHub IPA pipeline.
