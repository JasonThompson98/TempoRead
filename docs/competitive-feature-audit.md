# Competitive feature source audit: Apple Books and Outread

_Research snapshot: 2026-08-19_

## Purpose and evidence policy

This document is a primary-source inventory comparing the current TempoReader Swift sources with the current native Apple Books experience on iPhone/iPad and the current Outread speed-reading product. TempoReader status is classified as `parity`, `partial`, `missing`, or `out of scope / decision required`.

Evidence labels:

- **Verified**: stated in a current first-party Apple, Outread, or Apple App Store source.
- **Version-history verified**: the developer's App Store release notes say the capability shipped. This is strong product evidence, but not a complete behavioral specification.
- **Inferred / unavailable**: plausible from platform behavior or screenshots, but not established by the allowed primary sources. Do not treat it as a parity requirement without hands-on validation.

Current context:

- Apple behavior is based primarily on the Apple iPhone/iPad User Guide selected for iOS/iPadOS 26. Apple notes that Books and some media features vary by country, region, and device. [A1][A2]
- Outread's current US App Store listing reports version **2.9.1** and support for iPhone, iPad, and Mac, with iOS/iPadOS 18 or later and macOS 15 or later. Version 2.9 added German, Spanish, French, Japanese, Polish, and Portuguese localization in addition to English. [O1]
- Outread distinguishes free/basic and Outread+ functionality. The App Store exposes several active or legacy in-app-purchase SKUs, so the exact paywall and price shown to a specific user cannot be determined from the web listing alone. [O1]

## Product-positioning summary

Apple Books is a complete native reading ecosystem: commercial discovery and purchasing, polished reflowable/fixed-layout reading, annotations, iCloud continuity, reading goals, PDF handling, audiobooks, and family sharing. It does **not** document a native WPM-driven Guide mode, RSVP/Flash mode, speed-reading curriculum, or speed/comprehension analytics. [A1]-[A9]

Outread is a read-later, ebook/document, speed-reading, listening, and training product. Its defining features are Guide and Flash modes, granular speed/chunk controls, broad content ingestion, text-to-speech, training exercises, comprehension testing, and Apple Intelligence-assisted review tools. [O1]-[O4]

## TempoReader status summary

This status layer was verified against the current repository's `Models.swift`, `ReaderEngine.swift`, `ReaderView.swift`, `Importers.swift`, `LibraryStore.swift`, `LibraryView.swift`, `StatsView.swift`, and `TempoReadApp.swift`. `Parity` means the core competitor capability exists, not that its UI and edge cases are pixel-identical.

### Parity or meaningful TempoReader advantage

- **Four visual reading modes:** conventional Book, Guided, single-word RSVP, and Phrase. This covers Outread's core Guide/Flash distinction and adds a separately selectable Phrase mode.
- **Wide, persistent speed control:** 10–2,000 WPM, inline ±10 controls, slider, adaptive punctuation pacing, optional speed ramping, and visible text-size controls. The maximum exceeds Outread+'s advertised 1,500 WPM.
- **Chapter-aware Guide behavior:** Guide works on the current chapter, auto-advances completed pages, exposes chapter navigation, and shows chapter-relative reader progress.
- **Conventional page and scroll flows:** Book mode offers paged and continuous layouts.
- **Core appearance controls:** four themes, four font designs, brightness, bold text, font size, margins, and line spacing.
- **Core local-library states:** Want to Read, Reading, Finished, continue reading, search by book/author/source filename, grid/list, Recent/Title/Progress sorting, and named collections.
- **Local import baseline:** DRM-free EPUB, PalmDOC/MOBI, and text-based PDF with metadata/cover/chapter extraction where available.
- **EPUB inline images in reading order:** assets are anchored to word positions and rendered in Book and Guided modes, including during speed reading.
- **Basic navigation and annotation:** TOC, in-book text search, saved bookmarks, sentence highlights, sentence notes, annotation list, location jumps, back/forward history after jumps, and deletion.
- **Substantial reading analytics:** sessions, words, time, average WPM, estimated time saved, pages, seven-day minutes, streak, daily/yearly goals, per-book metrics, and optional chapter-boundary comprehension self-ratings.
- **Offline/local-first operation:** the current app stores imported assets, documents, positions, annotations, sessions, and preferences locally without an account.

### Partial parity: present but materially shallower

- **Native reader polish:** TempoReader has pages/scroll and themes, but lacks Curl/Fast Fade, automatic night appearance, character spacing, word spacing, justification, reset-theme, reading-menu-side preference, and orientation lock.
- **Location/navigation model:** TOC, search, bookmarks, saved position, chapter progress, and back/forward location history exist. Draggable whole-book scrubbing, page-number search, multi-word phrase search, and a richer visual location history are missing.
- **Guide customization:** automatic word highlighting is stronger than Apple Books' manual Line Guide, but dimming/guide style is not adjustable and Outread-style Marker/Underline alternatives are absent.
- **Guide flow:** TempoReader advances through cached, chapter-scoped pages. It does not offer Outread's continuous vertically centered auto-scroll assistant or Apple Books' manually draggable line guide with adjustable page dimming.
- **Chunking and focal controls:** Phrase supports fixed 2–5-word chunks, RSVP supports single words with an ORP focal letter, and speed modes expose ±25-word jump controls. There is no word-vs-character chunk algorithm, punctuation-aware chunk construction, configurable focal treatment, or configurable/press-and-hold jump behavior.
- **Punctuation pacing:** adaptive pacing and speed ramping exist, but users cannot tune individual sentence/chapter/punctuation delay multipliers.
- **Typography fidelity:** bold, paragraph starts, and inline images are modeled, but EPUB formatting is flattened into a small token model. Italic, underline, lists, tables, block quotes, code, richer heading hierarchy, CSS layout, and many internal-link semantics are not preserved as first-class rendering structures.
- **Image fidelity:** bitmap/data images work inline for EPUB; unsupported encodings display placeholders. Full SVG rendering, PDF inline images, MOBI image records, floats, captions/figure semantics, and text wrap around images are not complete.
- **Annotations:** sentence highlights/notes and point bookmarks exist, but arbitrary selection handles, highlight colors, underline, editing, bulk actions, share/export, Copy, Translate, and Search-selected-text actions are absent.
- **Collections:** custom collections exist, but each book has only one `collection` field. Apple Books-style membership in multiple collections, manual ordering, author sorting, collection deletion semantics, and automatic collection breadth are absent.
- **Storage lifecycle:** local deletion exists. Remove Download while retaining a cloud record, redownload, hide/unhide, automatic removal when finished, storage reporting, and recoverable deletion do not.
- **Goals/statistics:** goals, streak, sessions, weekly history, per-book stats, and comprehension self-ratings exist. Coaching/reminders, goal-completion notifications, disabling tracking, clearing/exporting history, longer trends, chapter-level statistics, robust idle detection, and a documented session model do not.
- **Comprehension:** a 1–5 self-rating can appear at chapter boundaries. This is not a reading-speed baseline test, question-based comprehension test, generated quiz, or adaptive training assessment.
- **Import UX:** Files import and `onOpenURL` document handoff exist, parsing runs in a detached task, and the store can process an array internally. The visible picker selects one file and presents a blocking import overlay; there is no dedicated share extension, drag/drop library import, cancelable background queue, extraction repair tool, or duplicate management.
- **PDF:** text extraction, per-page chapter markers, metadata, page count, and first-page cover exist. Page-faithful rendering, scanned-PDF OCR, PDF images, Markup, print, and PDF sharing are absent.
- **Accessibility:** several controls have accessibility labels and use native SwiftUI controls. There is no repository evidence of a complete VoiceOver reading order, Voice Control coverage, 200% Dynamic Type validation, Reduce Motion behavior, non-color highlight mode, Switch Control testing, or an accessibility audit.
- **International text:** the app has no localization resources and tokenizes primarily at whitespace boundaries. Robust CJK segmentation, RTL layout/advancement, locale-aware punctuation, and translated UI comparable to Outread's current localization are absent.
- **iPad adaptation:** native SwiftUI will adapt at a basic level, but there is no dedicated sidebar/tab choice, multi-column reader/library layout, drag/drop, keyboard command system, or pointer/multiwindow design.

### Missing competitor functionality

- **Text-to-speech / Listen mode:** no synchronized TTS, voices, background/lock-screen playback, media controls, headphones/AirPlay routing, or Flash-while-listening.
- **Cloud sync and cross-device continuity:** no iCloud/CloudKit or account-based sync for content, positions, annotations, settings, or statistics; no conflict handling.
- **Web/read-later ingestion:** no URL article extraction, paste-to-import, clipboard detection, JavaScript/paywall handling, web display-repair workflow, Pocket, Instapaper, or Pinboard.
- **Additional Outread document formats:** no DOC/DOCX, RTF, or TXT import through the current format enum/picker.
- **Training curriculum:** no Daily Lesson, exercises, levels, progression, training streak/reminder system, peripheral-vision drills, memory drills, saccade drills, or chunking games.
- **Objective testing:** no baseline/retest reading-speed test or question-scored comprehension test.
- **AI/language tools:** no translation, summary, Key Points, generated quiz, or AI tag suggestions.
- **Shareable knowledge workflow:** no quote-card image generation, plain-text annotation sharing, multi-annotation sharing, or dedicated annotation export.
- **Outread library features:** no tags, source/service filters, length sorting, Focus Filters, Apple Shortcuts/App Intents, built-in classic catalog, or staff picks/discovery.
- **Apple Books PDF tools:** no page-faithful PDF view, system Markup, AirPrint, or PDF share management.
- **Native ecosystem integration:** no widgets, Siri/App Intents, Handoff, Family Sharing, Apple Watch, CarPlay, Vision Pro-specific experience, or Mac target visible in the current source set.

### Out of scope or explicit product decision required

- **Commercial bookstore, paid purchases, samples/previews, personalized retail recommendations, and DRM fulfillment.** These are central to Apple Books but need not be TempoReader goals.
- **Purchased audiobook library and store, Watch audiobook downloads, and CarPlay audiobook retail playback.** A TTS Listen mode is a more directly relevant speed-reader feature.
- **DRM-protected Apple Books/Kindle support.** Both the current TempoReader importer and Outread reject protected content; bypassing DRM should not be a parity objective.
- **Swipe-down reader close.** Apple Books uses it for the reading pane, while the stated TempoReader product requirement reserves swipe-down for dismissing speed/text-size UI. This is an intentional interaction difference, not automatically a defect.

### Highest-value gap order

1. **Reader correctness and fidelity first:** profile the new cached chapter pagination on real devices, then deepen EPUB block semantics, image/SVG decoding, locale-aware tokenization, and accessibility before adding surface area.
2. **Navigation and annotation depth:** previous-location history, reliable cross-mode anchors, arbitrary text selection, editable/colorable annotations, and sharing/export.
3. **TTS Listen mode:** synchronized highlight, background/lock-screen audio, voices, playback rate, seek, route support, and chapter-aware progress.
4. **Import and share workflows:** TXT/RTF/DOCX, multi-file picker, share extension, drag/drop, cancelable background jobs, duplicate handling, and failure repair.
5. **Sync:** opt-in iCloud synchronization for documents, positions, annotations, preferences, and stats with an explicit offline/conflict model.
6. **Training/testing:** objective speed/comprehension baseline and retest before a large exercise curriculum.
7. **AI comprehension tools:** only after deterministic reading, privacy, source-linking, and annotation workflows are strong.

## Apple Books feature inventory

### 1. Home, discovery, and commercial catalog

Verified:

- Home surfaces current books, audiobooks, and PDFs; personalized next-read suggestions; Want to Read; and reading goals.
- Separate Library, Book Store, Audiobooks, and Search destinations.
- Search and browse a commercial catalog by title, author, series, or genre; view top charts, bestsellers, free books, special offers, personalized recommendations, and Apple-editor-curated collections.
- Free book samples and audiobook previews before purchase; paid `Buy` and free `Get` flows; no catalog subscription is required.
- Want to Read list, series handling, and annual finished-book tracking.

Sources: [A1][A10]

TempoReader comparison questions:

- Is there a useful Home/continue-reading surface rather than only a flat library?
- Are discovery and a commercial store intentionally out of scope, or should a DRM-free/public-domain catalog exist?
- Are Want to Read, Finished, Samples, and Series first-class states?

### 2. Core reading navigation and native interaction

Verified:

- Paginated navigation by edge tap or horizontal swipe; an optional setting allows either margin to advance.
- Continuous vertical scrolling is an alternative to page turns.
- Page-turn presentations include Curl and Fast Fade.
- Automatic reading-position saving when a book closes.
- Explicit page bookmarks, a bookmark list, and one-tap navigation back to a bookmark.
- Table of contents navigation plus press-and-drag fast scrubbing through the book.
- Search within a book by word, phrase, or page number.
- Previous-location and current-location history controls after a navigation jump.
- Reader orientation lock.
- Close the reader with a close button or swipe down from the top; swipe-down close is unavailable while vertical scrolling is enabled.
- Reading Menu position can be configured for the left or right side.

Sources: [A1][A2]

TempoReader comparison questions:

- Are gestures consistent with system expectations and free of conflicts with speed/appearance sheets?
- Can readers undo large navigation jumps?
- Are TOC, search, bookmark, and current-position navigation equally reachable in every reading mode?
- Does position persist accurately across font, orientation, layout, and mode changes?

### 3. Typography, themes, and layout

Verified:

- Font-size increase/decrease.
- Selectable reading fonts (Apple gives examples such as Original and Palatino).
- Optional Bold Text that does not change the intended reading position.
- Named page themes with coordinated fonts/backgrounds, including examples such as Quiet and Bold.
- Background appearance modes, automatic night behavior, and an in-reader screen-brightness control.
- Fine-grained sliders for line spacing, character spacing, word spacing, and page margins.
- Justified-text toggle.
- Reset customized theme to defaults.
- Fixed-layout content, PDFs, and manga can use vertical scrolling through their Appearance control.

Sources: [A1][A10]

TempoReader comparison questions:

- Does styling preserve EPUB emphasis, paragraph breaks, lists, links, images, and semantic headings?
- Can typography change without relayout jitter or losing position?
- Are line width, spacing, justification, boldness, font choice, brightness/background, and theme independently controllable?
- Are controls previewed live and dismissible without disturbing the reader?

### 4. Focus and accessibility

Verified:

- Line Guide dims the rest of the page and emphasizes one line.
- The guide can move by tapping above/below it, tapping page margins in paginated mode, or dragging directly to a line.
- Adjustable background dim level.
- The Apple Books App Store accessibility declaration includes VoiceOver, Voice Control, Larger Text at 200% or more, Dark Interface, differentiation without color alone, sufficient contrast, and Reduced Motion.

Sources: [A1][A10]

Important distinction:

- Apple Books' Line Guide is manually moved; Apple's documentation does not describe WPM-driven auto-advance.
- iOS system Spoken Content and VoiceOver can read onscreen material, but current Books pages do not document a Books-native read-aloud/TTS control. Treat system TTS and app-native TTS as different requirements.

TempoReader comparison questions:

- Is Guide mode fully usable with VoiceOver, Voice Control, Dynamic Type, Reduce Motion, increased contrast, and color-independent highlighting?
- Can users tune dimming/highlight intensity and avoid animation-induced jitter?

### 5. Selection, bookmarks, highlights, and notes

Verified:

- Arbitrary text selection using selection handles.
- Multiple highlight colors and underline style; edit or remove the annotation later.
- Notes attached to selected passages.
- Unified lists of bookmarks and highlights/notes; tap an item to return to its location.
- Individually or bulk-share highlights and notes.
- Individually or bulk-delete annotations.
- Translate, copy, share, or search the book for selected text.
- Share selected passages through the system share sheet or add them to Notes; store books can include a store link.

Sources: [A2][A3]

TempoReader comparison questions:

- Are annotations anchored robustly if text is reflowed or re-imported?
- Can annotations be edited, colored, listed, searched, shared, and deleted in bulk?
- Are text-selection tools available in Guide as well as conventional reading mode?

### 6. Library organization and storage lifecycle

Verified:

- Automatic collections such as Audiobooks, Want to Read, Finished, and My Samples.
- User-created named collections; one item can belong to multiple collections.
- Grid and list presentations.
- Sort by Recent, Title, Author, or Manual; manual ordering uses drag and drop.
- Remove a local download without removing cloud/redownload access.
- Hide and unhide purchased books.
- Optionally remove a download automatically when a book is finished.
- Deleting a collection does not delete its books.

Sources: [A1][A4]

TempoReader comparison questions:

- Does the library distinguish deleting a local asset, removing a library record, and removing a collection?
- Are grid/list, filtering, sorting, manual order, multi-collection membership, and item states supported?
- Can large libraries remain responsive and storage usage be managed intentionally?

### 7. EPUB, PDF, and fixed-layout content

Verified:

- Apple Books reads reflowable and fixed-layout EPUB content. Apple's Pages workflow explicitly exports an EPUB and opens it in Books from Files. [A11]
- PDFs received through Mail, Messages, or other apps can be saved to Books through the share sheet.
- PDFs can be shared by AirDrop/Mail/Messages, printed, and annotated with the system Markup tools.
- PDFs and other fixed-layout documents can use vertical scrolling.

Sources: [A1][A8][A11]

Not established by the current Books guide:

- The Books guide's dedicated import page explicitly documents PDF share-sheet import, while EPUB sideloading is established through the separate Apple Pages workflow. Avoid claiming a more specific Files-import UX without hands-on verification.

TempoReader comparison questions:

- Are EPUB internal links, SVG/raster images, lists, tables, headings, cover metadata, and fixed-layout semantics retained?
- Is PDF reading page-faithful, searchable, and annotatable, or only extracted to plain text?
- Can import happen through Files, drag/drop, share extension, and other-app handoff?

### 8. Cross-device continuity and platform integration

Verified:

- iCloud can sync reading position, bookmarks, notes, and highlights.
- Home, Library, and collections can sync separately through iCloud Drive/Books settings.
- Purchases from other devices can download automatically.
- Books content is accessible across iPhone, iPad, Mac, and Apple Vision Pro when configured.
- Family Sharing can share eligible Books purchases with up to five other family members; titles may be hidden.

Sources: [A6][A7][A9]

TempoReader comparison questions:

- Are content, preferences, positions, annotations, and statistics independently syncable?
- Is conflict resolution defined for offline reading on multiple devices?
- Are iPad layout, keyboard, pointer, multiwindow, and Mac/Catalyst experiences intentional?

### 9. Reading goals and habit tracking

Verified:

- Daily reading minutes, weekly history/records, reading streaks, and books/audiobooks finished during the year.
- Configurable daily-minute goal (default 5) and yearly finished-book goal (default 3).
- Optional inclusion of PDFs in reading goals.
- Manually mark a title as finished.
- Coaching nudges and goal/streak completion notifications, with separate controls.
- Turn goals off and clear stored reading-goal/history data.

Sources: [A5]

TempoReader comparison questions:

- Are goals based on time, words, chapters, books, WPM consistency, or a combination?
- Can readers inspect daily/weekly/monthly trends, streaks, completions, and per-book/session details?
- Can tracking be disabled and history cleared or exported?

### 10. Audiobooks and audio ecosystem

Verified:

- Full audiobook player with playhead seeking, pause, configurable forward/back skip duration, volume, and external headphone/car controls.
- Continuously adjustable narration speed with hold-to-reset to 1x.
- Sleep timer.
- AirPlay to HomePod, Apple TV, and Bluetooth speakers.
- Chapter/track list.
- Swipe down or close into a persistent mini-player.
- Some audiobooks include a supplemental PDF.
- Audiobook previews, purchases, offline downloads, CarPlay controls, and Apple Watch access.

Sources: [A9][A10]

Scope note:

- Audiobook retail and DRM playback may be strategically out of scope for TempoReader. App-native TTS over imported text is a separate, more directly comparable Outread feature.

## Outread feature inventory

### 1. Reading modes and playback controls

Verified:

- **Guide mode** advances a highlight through normally laid-out text to establish reading rhythm.
- **Flash mode** is Outread's RSVP implementation and displays a small centered chunk at a time.
- Adjustable reading speed in words per minute.
- Adjustable chunk length; a version-history update added the ability to force chunks to a fixed number of words instead of character-derived sizing.
- A Flash `Focus` option marks the middle letter in a distinct color.
- Tap a word to change reading position; Guide can be scrolled to backtrack or jump forward, then tapped to resume at a position.
- `Go Back` appears after large position changes such as changing chapters.
- Keyboard shortcut support on iPad includes pausing active speed reading.

Sources: [O1][O2][O3]

TempoReader comparison questions:

- Can Guide and Flash share a stable location model and switch without losing position?
- Are WPM, word/character chunking, punctuation delays, focus letter, step-back, tap-to-seek, and keyboard control present?
- Does Guide render a stable page and advance only after the page's visible words have been read?

### 2. Text-to-speech / Listen

Version-history verified:

- Text-to-speech reading mode with computer-generated voices and multiple languages.
- Continues while the device is locked or Outread is in the background.
- Works with headphones and AirPlay speakers.
- Voice selection and previews.
- Punctuation, sentence, and chapter-aware delays.
- A Flash display option while listening.
- Tap-to-seek, unified progress display, and `Go Back` support in TTS.
- Reader Preferences provides a larger live preview for Flash, Guide, and TTS settings.

Source: [O1]

TempoReader comparison questions:

- Is TTS a first-class synchronized reading mode with background audio, lock-screen controls, route selection, voice/language controls, and word highlighting?
- Can users tune speaking rate independently from visual Guide/Flash WPM?

### 3. Content ingestion and format fidelity

Verified:

- Add webpages using a URL, pasteboard content, Safari/other-app share extension, and a `Paste` command that detects clipboard content.
- Import DRM-free EPUB, PDF, DOC, RTF, and TXT.
- Outread's official site additionally says it integrates with Pocket and Instapaper; the current App Store plan description explicitly lists Instapaper for Outread+.
- Files dropped on the library list can be imported.
- Import can continue in the background.
- Links that resolve directly to files can be downloaded and imported automatically.
- Web import supports content such as code, tables, videos, and numbered lists, and can fetch JavaScript-dependent sites.
- `Resolve Display Issues` lets the user identify which portions of a webpage should be imported.
- EPUB internal links, author metadata, SVG images, and inline images during speed reading.
- Improved PDF extraction and PDF chapter-marker import.
- Content is available offline.

Sources: [O1][O2][O3][O5]

Conflict/caveat:

- Outread's current official home page names both Pocket and Instapaper, while the current App Store feature list names Instapaper only. Treat Pocket support and its plan requirements as **needs hands-on verification** rather than a settled parity requirement. [O1][O2]
- DRM-protected Kindle and most Apple Books purchases are explicitly unsupported. [O1]

TempoReader comparison questions:

- Which ingestion paths and formats are truly supported, and what fidelity is guaranteed for each?
- Can the user repair failed article extraction rather than simply receiving malformed text?
- Are imports cancellable, background-safe, duplicate-aware, and resilient to large files?

### 4. Typography and reader customization

Verified:

- Font selection and a `Fast Font` that bolds the first portion of words.
- Theme, contrast, line spacing, line width/side margins, and text alignment preferences.
- Outread+ themes listed as Black & White/OLED, Sepia, and Gray; version history also identifies a Violet theme.
- Speed, chunk length, and other mode-specific preferences.
- Live Preview for Flash, Guide, and TTS preferences.

Sources: [O1][O2][O3]

TempoReader comparison questions:

- Can bold-emphasis techniques avoid changing glyph metrics and causing jitter?
- Do customization settings remain legible at accessibility sizes and on OLED/dark backgrounds?
- Are preferences global, per mode, and/or overridable per book?

### 5. Bookmarks, notes, and sharing

Verified:

- Select a passage and save it as a bookmark.
- Bookmark color, attached note, removal, and sharing as either an image or plain text.
- Outread+ advertises unlimited bookmarks and notes; therefore basic use may be limited.

Sources: [O1][O4]

TempoReader comparison questions:

- Can users create and revisit annotations without leaving Guide/Flash?
- Are shareable quote cards and plain-text exports useful additions?

### 6. AI-assisted comprehension and language tools

Verified or version-history verified:

- Translate imported text into supported languages.
- Apple Intelligence-powered summary generation.
- Key Points identifies important passages and allows saving them as bookmarks.
- AI-generated comprehension quiz.
- AI tag suggestions for library organization.
- Outread says these Apple Intelligence features require a compatible device on the newest OS.

Sources: [O1][O4]

TempoReader comparison questions:

- Are AI features local/on-device, opt-in, and clearly separated from deterministic reading statistics?
- Can summary, key points, quiz results, and translations preserve links back to source locations?

### 7. Training and assessment

Verified or version-history verified:

- Reading-speed and comprehension test.
- Exercises targeting peripheral vision, eidetic memory, short-term memory, and chunking.
- A Daily Lesson assembles guided exercise sets with progress, streaks, and reminders.
- Eight new training exercises were added in version 2.6.1, including Saccade Sprint, Reversed Crossword, Word Hunt, and Word Pairs.
- Level progression, feedback, set summaries, and exercise visuals.

Sources: [O1][O2]

Evidence caveat:

- Outread's older official home copy says it provides four exercises, while the newer App Store history says eight new exercises were later added. The current total exercise count is therefore not safely derivable from these pages; only the named capabilities are verified.

TempoReader comparison questions:

- Does the product aim only to facilitate fast reading, or also teach and measure it?
- Are baseline/retest comprehension scores, progression, streaks, daily plans, reminders, and adaptive difficulty planned?

### 8. Library, discovery, and organization

Verified or version-history verified:

- Filter by source/service or tags; sort by date, length, or title.
- AI tag suggestions.
- Home tab surfaces important features and content.
- Built-in free classic-book catalog for Outread+.
- Discovery includes staff picks and a book grid/details pager.
- iPad can use either a sidebar or tab bar; sidebar tags can be reordered or hidden.

Sources: [O1][O3]

TempoReader comparison questions:

- Are tags, smart filters, content source, length, date, title, author, completion, and manual collections all navigable at scale?
- Is iPad information architecture adaptive rather than a stretched phone layout?

### 9. Sync, account, offline use, and platform reach

Verified:

- An optional Outread account syncs content, reading history, and preferences between devices.
- The App Store further describes library, preferences, and reading-stat sync.
- Offline access.
- Universal availability on iPhone, iPad, and Mac.

Sources: [O1][O2]

TempoReader comparison questions:

- Does sync cover assets, locations, annotations, tags, settings, history, and aggregate statistics?
- Is an account optional, and is local-only operation complete?

### 10. Reading statistics

Verified at a high level:

- Reading progress and reading statistics are monitored and synced.
- Daily Lesson has its own progress and streak tracking.

Source: [O1]

Unavailable from first-party web documentation:

- The exact current statistics schema, chart granularity, session definition, idle-time handling, WPM calculation, chapter-versus-book progress behavior, and export options are not specified. These require hands-on product inspection.

## Comparison-ready capability matrix

Use this matrix as the checklist for the TempoReader code/product audit. `—` means the competitor does not document the capability, not proof that it is impossible.

| Capability cluster | Apple Books | Outread | TempoReader audit target |
|---|---|---|---|
| Paginated and continuous reading | Curl/Fast Fade/pages/scroll | Full-text Guide reader; scrolling and tap-to-seek | Page stability, gesture fidelity, position retention |
| Speed reading | Manual Line Guide only | Guide + Flash RSVP | WPM accuracy, chunks, focus, punctuation pacing |
| Text to speech | Audiobooks; no verified app-native ebook TTS | Background/lock-screen/AirPlay TTS | Synchronized Listen mode and audio controls |
| Typography | Deep font, spacing, margin, justification, theme controls | Font/Fast Font/theme/contrast/spacing/width/alignment | Fidelity, no jitter, live preview, accessibility |
| Navigation | TOC, search, bookmarks, history, scrubbing | Chapters, tap/scroll seek, Go Back, internal links | Cross-mode location model and chapter-relative progress |
| Annotations | Highlights, underline, notes, lists, bulk actions | Colored passage bookmarks, notes, image/text sharing | Robust anchors and Guide/Flash selection UX |
| Import | EPUB/PDF ecosystem workflows | Web/share/paste/URL; EPUB/PDF/DOC/RTF/TXT | Format matrix, fidelity, repair, background import |
| Inline media | Rich EPUB/fixed layout | Images/SVG even during speed reading | Correct order, sizing, accessibility, performance |
| PDF | Page-faithful reading, share/print/Markup | Extracted reading, chapter markers | Decide page-faithful vs extracted-text modes |
| Library | Collections/states/grid/list/sort/manual order | Tags/source filters/sort/Home/discovery | Large-library IA and lifecycle semantics |
| Sync | iCloud positions/content/annotations/library | Optional account: content/history/preferences/stats | Offline-first sync scope and conflict behavior |
| Goals and stats | Daily minutes, yearly books, streaks, coaching | Progress/stats plus training streaks | Session accuracy, chapter/book stats, goals, privacy |
| Training | — | Daily Lesson, exercises, levels, tests | Curriculum and comprehension strategy |
| AI | — in cited Books reader docs | Summary, Key Points, Quiz, tags, translation | Opt-in/on-device model and source traceability |
| Ecosystem | Store, audiobooks, CarPlay, Watch, Family Sharing | iPhone/iPad/Mac, Pocket/Instapaper caveat | Explicit scope boundaries and platform roadmap |

## Items that require hands-on competitor validation

Primary-source web materials were insufficient to establish these details:

- Exact Apple Books two-page/spread behavior on each iPad size and orientation.
- Apple Pencil-specific Books interactions beyond the general iPad Markup system.
- Whether all EPUB CSS, scripting, media overlays, audio/video, and accessibility metadata survive Apple Books rendering.
- Exact Outread Guide page-turn timing, chapter-relative progress UI, and memory/loading strategy.
- Outread's exact current WPM range for basic users; only the Outread+ maximum of 1,500 WPM is stated.
- Current Outread total exercise count and detailed scoring models.
- Exact Outread reading-stat fields and session/idle rules.
- Current Pocket support and its pricing tier, due to conflicting official descriptions.
- Exact current Outread subscription/lifetime price shown in-app, because the App Store page lists multiple duplicate/legacy SKUs.

## Repository documentation drift found during the audit

The current Swift sources should be treated as authoritative until the project documentation is refreshed:

- `README.md` and `HANDOFF.md` still describe only two reading modes, while the app now implements Book, Guided, RSVP, and Phrase.
- `README.md` and `ARCHITECTURE.md` still say EPUB images are flattened or omitted, while the importer and reader now persist and render inline EPUB images.
- Older documentation does not describe annotations, collections, reading-status shelves, goals, streaks, comprehension checkpoints, chapter-scoped Guide pagination, or the expanded theme/layout controls.
- The repository/app target is named `TempoRead`, while product discussion frequently uses `TempoReader`; the public product name should be standardized before release-facing documentation and store metadata are produced.

## Sources

### Apple

- [A1] [Read books in Books on iPhone — iOS 26](https://support.apple.com/guide/iphone/read-books-iphc1af7c57/26/ios/26)
- [A2] [Read books in Books on iPad — iPadOS 26](https://support.apple.com/guide/ipad/read-books-ipadc8494b6b/26/ipados/26)
- [A3] [Annotate books on iPhone](https://support.apple.com/guide/iphone/annotate-books-iph17bf340c1/26/ios/26)
- [A4] [Organize books on iPhone](https://support.apple.com/guide/iphone/organize-books-iphab219b91/26/ios/26)
- [A5] [Set reading goals on iPhone](https://support.apple.com/guide/iphone/set-reading-goals-iph6013e96f4/26/ios/26)
- [A6] [Access books on other Apple devices](https://support.apple.com/guide/iphone/access-books-on-other-apple-devices-iphb886e1752/26/ios/26)
- [A7] [Troubleshoot Apple Books syncing](https://support.apple.com/en-us/118661)
- [A8] [Read PDF documents in Books on iPhone](https://support.apple.com/guide/iphone/read-pdfs-iphab2193d5/26/ios/26)
- [A9] [Listen to audiobooks in Books on iPhone](https://support.apple.com/guide/iphone/listen-to-audiobooks-iphac1971248/26/ios/26)
- [A10] [Apple Books — App Store](https://apps.apple.com/us/app/apple-books/id364709193)
- [A11] [Create and open an EPUB book in Pages](https://support.apple.com/en-us/118122)

### Outread

- [O1] [Outread: Speed Reading — Apple App Store](https://apps.apple.com/us/app/outread-speed-reading/id778846279)
- [O2] [Outread official product page](https://outreadapp.com/)
- [O3] [Outread Help: adding and managing content](https://outreadapp.com/help)
- [O4] [Outread with Liquid Glass and Apple Intelligence](https://outreadapp.com/blog/outread-liquid-glass)
- [O5] [Outread privacy policy](https://outreadapp.com/privacy-policy)
