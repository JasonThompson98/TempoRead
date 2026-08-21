$ErrorActionPreference = 'Stop'

$readerView = Get-Content -Raw (Join-Path $PSScriptRoot '..\ReaderView.swift')
$readerEngine = Get-Content -Raw (Join-Path $PSScriptRoot '..\ReaderEngine.swift')
$models = Get-Content -Raw (Join-Path $PSScriptRoot '..\Models.swift')
$libraryStore = Get-Content -Raw (Join-Path $PSScriptRoot '..\LibraryStore.swift')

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
Assert-SourceDoesNotMatch $readerView 'stride\(from: 0, to: engine\.tokens\.count, by: 160\)' `
    'Book page size must not be a fixed 160-word chunk.'
Assert-SourceMatch $readerView 'BookReaderPane[\s\S]*?GeometryReader[\s\S]*?paginationCache\.pages' `
    'Book page mode must paginate from its actual viewport.'
$bookPagedReader = [regex]::Match(
    $readerView,
    'private func pagedReader\([\s\S]*?private func pageIndex\('
).Value
Assert-SourceDoesNotMatch $bookPagedReader 'ScrollView\s*\{' `
    'Book page mode must render a complete fitted page without vertical scrolling.'
Assert-SourceMatch $readerView 'let firstLineIndent: CGFloat' `
    'The word-wrap layout must support first-line paragraph indentation.'
Assert-SourceMatch $readerEngine 'if mode == \.book[\s\S]{0,700}readingSecondsDelta: sessionSeconds' `
    'Book-mode time and traversed words must be recorded when its segment ends.'
Assert-SourceMatch $readerEngine 'func trackBookPosition\(at index: Int\)' `
    'Book scrolling must update reading position so words-read and speed statistics remain meaningful.'
Assert-SourceMatch $readerEngine 'func setReaderActive\(_ active: Bool\)' `
    'Book reading time must exclude time while the app is inactive.'
Assert-SourceDoesNotMatch $readerView 'proposal\.width \?\? \.infinity' `
    'Word wrapping must never measure at infinite width and then place at finite width.'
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
Assert-SourceMatch $readerView 'WPM[\s\S]{0,160}min left' `
    'Book mode must show words per minute and anticipated minutes remaining together.'

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
    throw "Reader regression contracts failed: $($failures.Count)"
}

Write-Output 'Reader regression contracts passed.'
