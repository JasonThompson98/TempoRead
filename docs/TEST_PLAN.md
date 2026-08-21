# TempoRead Test Plan

## Build gate

- GitHub Actions completes `xcodebuild` for a generic iOS device with signing disabled.
- `TempoRead.ipa` contains `Payload/TempoRead.app`.
- IPA can be imported by the user's current LiveContainer version and launched.

## Import matrix

Test at least one of each:

- EPUB 2 novel with multi-chapter spine.
- EPUB 3 book with XHTML chapters and percent-encoded filenames.
- DRM-free PalmDOC-compressed MOBI.
- DRM-free uncompressed MOBI.
- Text-native PDF.
- Image-only PDF (expected: clear rejection message).
- DRM/encrypted MOBI (expected: clear rejection message).

## Reader behavior

- 10 WPM, 300 WPM, 1,000 WPM, 2,000 WPM.
- Plus/minus controls always move by exactly 10 WPM.
- Slider never produces a non-10 multiple.
- Pause/resume maintains position.
- Exit/reopen maintains position.
- Jump backward/forward never leaves the valid word range.
- Guided mode follows the active row.
- RSVP focus letter remains visually centered enough for short and long words.
- Sentence punctuation produces visibly longer pauses than ordinary tokens.
- Reader page-layout unit tests verify exact line height, contiguous page ranges, dynamic
  bottom-padding repagination, and the shared rendered/paginated word metric.

## Metrics

- Active time increases only while playback is running.
- Words read increases during playback.
- Average WPM is zero before meaningful reading time exists.
- Progress reaches 100% on the final word.
- EPUB/MOBI page metrics match the 250-word-page convention.
- PDF displays its real source page count.
- Aggregate stats equal the sum of book stats.

## Persistence and destructive actions

- Force-close and relaunch after reading; progress survives.
- Delete a book; source and extracted text are removed.
- Import two books with the same filename; both remain distinct.

## Device checks

- iPhone portrait.
- iPhone landscape.
- iPad portrait/landscape if available.
- Light mode and dark mode.
- Dynamic Type larger accessibility settings (UI should remain usable even though reading text size is separately controlled).
