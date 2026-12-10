$ErrorActionPreference = 'Stop'

$readerView = Get-Content -Raw (Join-Path $PSScriptRoot '..\ReaderView.swift')
$readerEngine = Get-Content -Raw (Join-Path $PSScriptRoot '..\ReaderEngine.swift')
$readerPageLayout = Get-Content -Raw (Join-Path $PSScriptRoot '..\ReaderPageLayout.swift')
$models = Get-Content -Raw (Join-Path $PSScriptRoot '..\Models.swift')
$libraryStore = Get-Content -Raw (Join-Path $PSScriptRoot '..\LibraryStore.swift')
$statsView = Get-Content -Raw (Join-Path $PSScriptRoot '..\StatsView.swift')
$project = Get-Content -Raw (Join-Path $PSScriptRoot '..\..\project.yml')
$allSwift = (Get-ChildItem (Join-Path $PSScriptRoot '..') -Filter '*.swift' | ForEach-Object {
    Get-Content -Raw $_.FullName
}) -join "`n"

$failures = [System.Collections.Generic.List[string]]::new()

function Assert-SourceMatch {
    param(
        [string] $Source,
        [string] $Pattern,
        [string] $Message
    )
    if ($Source -notmatch $Pattern) {
        $failures.Add($Message)
    }
}

function Assert-SourceDoesNotMatch {
    param(
        [string] $Source,
        [string] $Pattern,
        [string] $Message
    )
    if ($Source -match $Pattern) {
        $failures.Add($Message)
    }
}

# The app cannot be compiled or UI-tested on this Windows host. These contracts guard
# the user-visible implementation seams until the iOS UI test target can run on macOS.
Assert-SourceMatch $readerView 'private func readerTapGesture\(engine: ReaderEngine\) -> some Gesture' `
    'Reader content must have one shared tap gesture.'
Assert-SourceMatch $readerView 'TapGesture\(count: 2\)[\s\S]{0,700}engine\.togglePlayback\(\)' `
    'A double tap must toggle speed-reading playback.'
Assert-SourceMatch $readerView 'TapGesture\(count: 1\)[\s\S]{0,700}engine\.showControls\.toggle\(\)' `
    'A single tap must toggle the reading-pane controls.'
Assert-SourceDoesNotMatch $readerView '\.onTapGesture\s*\{\s*engine\.togglePlayback\(\)\s*\}' `
    'Individual panes must not reinterpret a single tap as play/pause.'
Assert-SourceMatch $readerEngine 'struct ORPAlignedLayout: Layout' `
    'Word mode must use a layout that anchors the ORP rather than centering the whole word.'
Assert-SourceMatch $readerEngine 'let pivotCenterX = bounds\.midX' `
    'The ORP must be aligned to the horizontal center of the reading viewport.'
Assert-SourceMatch $readerEngine 'firstIndex\(where: \\.isLetterOrNumber\)' `
    'Surrounding punctuation must not shift the selected ORP within a word.'
Assert-SourceDoesNotMatch $readerView 'stride\(from: 0, to: engine\.tokens\.count, by: 160\)' `
    'Book page size must not be a fixed 160-word chunk.'
Assert-SourceMatch $readerView 'BookReaderPane[\s\S]*?GeometryReader[\s\S]*?paginationCache\.pages' `
    'Book page mode must paginate from its actual viewport.'
$bookPagedReader = [regex]::Match(
    $readerView,
    'private func pagedReader\([\s\S]*?private func contentBlock\('
).Value
Assert-SourceDoesNotMatch $bookPagedReader 'ScrollView\s*\{' `
    'Book page mode must render a complete fitted page without vertical scrolling.'
Assert-SourceMatch $readerView 'let firstLineIndent: CGFloat' `
    'The word-wrap layout must support first-line paragraph indentation.'
Assert-SourceMatch $libraryStore 'if session\.mode == \.book[\s\S]{0,230}readingSeconds \+= session\.readingSeconds' `
    'Book segments must save time independently of position and playback words.'
Assert-SourceMatch $readerEngine 'func trackBookPosition\(at index: Int\)' `
    'Book scrolling and page turns must save reading position.'
$bookPositionTracking = [regex]::Match(
    $readerEngine,
    'func trackBookPosition\([\s\S]*?func navigateBack\('
).Value
Assert-SourceDoesNotMatch $bookPositionTracking 'sessionWords|unsavedWords|wordsTraversedDelta' `
    'Viewport position changes must never add playback words, in either direction.'
Assert-SourceMatch $models 'var playbackWords: Int \{ mode\.isSpeedReading \? max\(0, wordsRead\) : 0 \}' `
    'Historical Book navigation must contribute zero words to playback metrics.'
Assert-SourceMatch $readerEngine 'if mode == \.book, target != currentIndex \{\s*bookReadingTracker\.update\(\.left, at: uptime\)\s*bookNavigationRevision \+= 1' `
    'Explicit jumps must end the old exposure before moving the Book position.'
Assert-SourceMatch $bookPagedReader 'let visibleWords = firstEligible\.\.<currentPage\.upperBound[\s\S]*?engine\.showBookWords\(Set\(words\), pace: pace\)' `
    'Paged Book estimates must start at the landing word and stop at the current page boundary.'
Assert-SourceMatch $readerView '\.onPreferenceChange\(BookVisibleWordsKey\.self\)[\s\S]{0,180}showScrollingBookWords\(visible\)' `
    'Scrolling Book estimates must be driven by viewport visibility.'
Assert-SourceMatch $models 'var bookReadingEstimate: BookReadingEstimate\? = nil' `
    'Existing activity must decode without a Book word estimate.'
Assert-SourceMatch $libraryStore 'metrics\.playback\.words \+= session\.playbackWords' `
    'Chapter word totals must use playback words only.'
Assert-SourceMatch $readerView 'LongPressGesture\(\)\.exclusively\(before: TapGesture\(\)\)' `
    'Book words must support both starting and extending a selection.'
Assert-SourceMatch $readerView 'kind: \.highlight,\s*range: selection\.range' `
    'Highlighting must save the exact selected token range.'
Assert-SourceMatch $readerEngine 'func setReaderActive\(_ active: Bool\)' `
    'Book reading time must exclude time while the app is inactive.'
Assert-SourceDoesNotMatch $readerView 'proposal\.width \?\? \.infinity' `
    'Word wrapping must never measure at infinite width and then place at finite width.'
$wordWrapLayout = [regex]::Match(
    $readerView,
    'private struct WordWrapLayout: Layout[\s\S]*?private struct ReaderNavigationSheet'
).Value
Assert-SourceMatch $wordWrapLayout 'func sizeThatFits\([\s\S]*?layout\(subviews: subviews, proposal: proposal\)\.size' `
    'Word wrapping must measure paragraph height using the parent proposal.'
Assert-SourceMatch $wordWrapLayout 'func placeSubviews\([\s\S]*?let result = layout\(subviews: subviews, proposal: proposal\)' `
    'Word placement must use the same width proposal so a late wrap cannot overlap the next paragraph.'
$readerWordText = [regex]::Match(
    $readerView,
    'private struct ReaderWordText: View[\s\S]*?private struct ReaderPhraseText: View'
).Value
Assert-SourceDoesNotMatch $readerWordText '\.frame\(width:\s*measuredSize\.width' `
    'Reader words must use their rendered SwiftUI intrinsic width; a separately measured fixed width clips or overlaps italic and mixed-weight text.'
Assert-SourceDoesNotMatch $readerWordText '\.lineLimit\(' `
    'Reader words must never truncate imported text with synthetic ellipses.'
Assert-SourceMatch $readerWordText '\.fixedSize\(horizontal:\s*true,\s*vertical:\s*true\)' `
    'Reader words must expose their full rendered intrinsic size to the wrapping layout.'
Assert-SourceMatch $models 'struct ChapterReadingMetrics' `
    'Chapter-level reading metrics must have a stable saved-data representation.'
Assert-SourceMatch $models 'var chapterStartWordIndex: Int\?' `
    'Reading sessions must retain their chapter identity across launches.'
Assert-SourceMatch $readerEngine 'splitSessionAtChapterBoundaryIfNeeded\(\)' `
    'Reading sessions must be split when traversal enters another chapter.'
Assert-SourceMatch $readerEngine 'chapterStartWordIndex: sessionChapterStartWordIndex' `
    'Every newly saved session must include its chapter identity.'
Assert-SourceMatch $libraryStore 'func chapterMetrics\(for bookID: UUID' `
    'Saved sessions must be aggregatable per book and chapter.'
Assert-SourceMatch $statsView 'Playback WPM' `
    'Reading stats must label measured pace as playback WPM.'
Assert-SourceMatch $readerView 'chapterTimeRemainingLabel\(atWPM:' `
    'The reader header must show anticipated chapter reading time.'
Assert-SourceMatch $readerView 'private func readerChrome\(' `
    'Reader controls must overlay the reading viewport instead of resizing it.'
Assert-SourceMatch $readerView 'private func relativePageFooter\(' `
    'The relative page number must be rendered as a persistent footer overlay.'
Assert-SourceDoesNotMatch $readerView 'rectangle\.compress\.vertical|Hide reading controls|Show reading controls' `
    'The reading UI must not include a dedicated hide/show-controls button.'
Assert-SourceMatch $readerEngine 'chapterPagesRemaining' `
    'The reader header must be able to show pages remaining in the current chapter.'
Assert-SourceMatch $readerView 'engine\.setViewportPages\(pages\)' `
    'Chapter pages remaining must be derived from the pages fitted to the current viewport.'
Assert-SourceMatch $readerView '@AppStorage\("readerBottomPadding"\)[^\n]*readerBottomPadding' `
    'Reader bottom padding must be persisted as an appearance setting.'
Assert-SourceMatch $readerView 'Slider\(value: \$readerBottomPadding, in: 0\.\.\.150, step: 1\)' `
    'Reader bottom padding must be adjustable from 0 through 150 pixels.'
Assert-SourceMatch $readerPageLayout 'let bottomPadding: CGFloat' `
    'Viewport pagination must cache separately for each bottom-padding value.'
Assert-SourceMatch $readerPageLayout 'viewportHeight - topPadding - bottomPadding' `
    'Viewport page capacity must be recalculated from the selected bottom padding.'
Assert-SourceMatch $readerPageLayout 'static let footerClearance: CGFloat' `
    'Reader pagination must reserve a dedicated clearance for the persistent page footer.'
Assert-SourceMatch $readerPageLayout 'bottomPadding:\s*bottomPadding \+ ReaderPageLayout\.footerClearance' `
    'The pagination viewport must exclude the same footer clearance used by rendering.'
Assert-SourceMatch $readerView 'private var contentBottomPadding: CGFloat \{ CGFloat\(style\.bottomPadding\) \+ ReaderPageLayout\.footerClearance \}' `
    'Reader content must stay above the persistent page footer even when user bottom padding is zero.'
Assert-SourceMatch $readerView 'ReaderPageLayout\.lines\(' `
    'On-screen word placement must use the shared reader line-layout module.'
Assert-SourceMatch $readerPageLayout 'let result = lines\(' `
    'Pagination must use the same line-layout module as on-screen placement.'
Assert-SourceDoesNotMatch $readerView 'final class GuidedPaginationCache' `
    'The obsolete independent pagination estimator must not return.'
Assert-SourceDoesNotMatch $readerView 'enum ReaderTextStyler' `
    'Typography styling must remain local to the shared reader layout module.'
Assert-SourceMatch $readerPageLayout 'enum ReaderTextStyler' `
    'The reader layout module must own the typography used by rendering and measurement.'
Assert-SourceDoesNotMatch $readerPageLayout 'measuredWidth[\s\S]{0,120}\+ 6' `
    'Pagination must not inflate every word with an unrendered width allowance.'
Assert-SourceMatch $project 'TempoReadTests:' `
    'The project must retain its executable reader-layout unit-test target.'
Assert-SourceMatch $readerView '\.statusBarHidden\(true\)' `
    'The reader must hide the iOS status bar.'
Assert-SourceMatch $allSwift '(?s)setCategory\([^\n]*(?:\.ambient|mixWithOthers)' `
    'The app audio session must coexist with music already playing on the device.'
Assert-SourceMatch $libraryStore 'func resetLifetimeReadingStats\(\)' `
    'The store must support resetting lifetime reading statistics.'
Assert-SourceMatch $libraryStore 'func resetReadingStats\(for bookID: UUID\)' `
    'The store must support resetting statistics for one book.'
Assert-SourceMatch $statsView 'Reset lifetime statistics' `
    'The lifetime statistics reset must be exposed in the statistics UI.'
Assert-SourceDoesNotMatch $allSwift '(?i)comprehension' `
    'All comprehension features and concepts must be removed.'
Assert-SourceDoesNotMatch $allSwift 'Read at the pace your attention can handle' `
    'The library landing-page subtext must be removed.'

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
    throw "Reader regression contracts failed: $($failures.Count)"
}

Write-Output 'Reader regression contracts passed.'
