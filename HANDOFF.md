# TempoRead v0.1.0 Handoff

## What is implemented

- SwiftUI iPhone/iPad app targeting iOS 17+.
- Local import from Files for EPUB, MOBI, and PDF.
- EPUB spine extraction through ZIPFoundation.
- PDF text extraction through PDFKit.
- DRM-free MOBI/PalmDOC text extraction without a separate MOBI framework.
- Single-word RSVP reader with ORP focal letter.
- Guided reader with moving word highlight and automatic row following.
- WPM control from 10 to 2000 in exact 10-WPM steps.
- Persistent per-book progress.
- Per-book and aggregate reading metrics.
- Sentence-aware timing pauses.
- Adjustable RSVP and guided text size.
- Light/dark system appearance.
- Custom app icon.
- GitHub Actions unsigned IPA build + artifact upload + tagged GitHub release.

## First GitHub build

Upload this repository, then run **Actions → Build TempoRead IPA → Run workflow**. The output artifact is **TempoRead-IPA**, containing `TempoRead.ipa`.

## Validation already performed in the handoff environment

- Every Swift source file passes `swiftc -parse` syntax validation with Swift 6.2.1.
- `project.yml` parses as YAML.
- `Info.plist` parses as a valid property list.
- Asset-catalog JSON parses successfully.
- Repository structure and GitHub workflow are present.

## Validation that still requires GitHub/macOS

The handoff environment is Linux and has no iOS SDK, SwiftUI, PDFKit, or Xcode. Therefore the first GitHub Actions run is the authoritative compile/link test. If Xcode surfaces an Apple-SDK-specific type error, use the uploaded `xcodebuild.log` from the failed workflow run for the next patch.

## Important scope boundaries

- No DRM bypass.
- No OCR for scanned/image-only PDFs.
- EPUB/MOBI are optimized into text for speed reading rather than rendered as replica pages.
- EPUB/MOBI page counts use a 250-word/page estimate; PDF total page count comes from the source PDF.
