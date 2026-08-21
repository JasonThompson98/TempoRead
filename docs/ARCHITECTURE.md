# TempoRead Architecture

## Design goals

TempoRead is deliberately local-first and narrow: import books, normalize text, speed-read, persist progress, and report understandable metrics. It does not render a full EPUB layout engine because that would add complexity without helping the RSVP/guided-reading use case.

## Data flow

1. `LibraryView` opens the iOS Files picker.
2. `LibraryStore` takes security-scoped access long enough to copy the selected source into the app's Documents container.
3. `DocumentParser` dispatches to the PDF, EPUB, or MOBI importer.
4. The importer returns normalized text plus basic metadata.
5. `LibraryStore` stores extracted UTF-8 text in `Documents/TempoRead/Texts` and book metadata in `library.json`.
6. `ReaderEngine` tokenizes the text into words, advances at the selected WPM, and batches progress writes.
7. `LibraryStore` aggregates per-book metrics for the stats view.

## Reader page layout

`ReaderPageLayout` is the single layout module for Book and Guide text. Its interface accepts
the viewport, typography, spacing, padding, and normalized document content and returns fitted
line and page results. The same line-layout implementation drives both pagination and SwiftUI
word placement; callers must not maintain a second word-width or wrapping estimator.

`ReaderPaginator` owns caching behind that interface. Every setting that changes geometry is
part of the configuration cache key, so changing orientation, font, margins, spacing, or bottom
padding produces new viewport pages and immediately updates page-relative reader metrics.

## Reader timing

The base interval is `60 / WPM` seconds. TempoRead applies a modest pause multiplier after commas, semicolons/colons, sentence endings, and unusually long tokens. This makes the displayed WPM a target pacing setting while the measured average WPM reflects actual active reading time.

## Metrics definitions

- **Average WPM:** traversed words / active reader seconds × 60.
- **Words read:** words traversed while the reader is actively running. Rereads count again.
- **Percent complete:** current reading position / total words.
- **Pages read:** percent complete × total pages.
  - PDF total pages come from PDFKit.
  - EPUB/MOBI use an estimated 250 words per page.
- **Reading time:** active playback time; paused time does not count.

## File-format behavior

### PDF
PDFKit extracts the document text layer. Image-only scanned PDFs are rejected rather than pretending OCR succeeded.

### EPUB
ZIPFoundation reads the EPUB archive. TempoRead parses `META-INF/container.xml`, locates the OPF package, follows the spine, extracts XHTML/HTML, and flattens markup into reading text.

### MOBI
TempoRead implements the Palm Database/PalmDOC text path directly for unencrypted MOBI files, including PalmDOC compression type 1 (none) and 2 (PalmDOC LZ-style compression). DRM/encrypted MOBI is rejected.

## Persistence

There is no database dependency. Metadata is Codable JSON and extracted text is plain UTF-8. This keeps migrations and backup behavior understandable for an app that runs inside LiveContainer.
