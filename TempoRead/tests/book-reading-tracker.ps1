$ErrorActionPreference = 'Stop'
$tracker = Get-Content -Raw (Join-Path $PSScriptRoot '..\BookReadingTracker.swift')
$checks = @'
let page = Set(0..<300)
let landing = Set(3_000..<3_300)

var paged = BookReadingTracker()
paged.update(.visible(page, pace: 100), at: 0)
paged.update(.visible(page, pace: 600), at: 30)
paged.update(.left, at: 59)
precondition(paged.drain(at: 59) == nil, "59 seconds fails the cutoff")
paged.update(.visible(landing, pace: 100), at: 59)
precondition(paged.drain(at: 118) == nil, "The jump starts a new exposure")
paged.update(.visible(page, pace: 100), at: 119)
precondition(paged.drain(at: 119)?.words == 300, "60 seconds qualifies the destination only")
paged.update(.visible(landing, pace: 100), at: 179)
precondition(paged.drain(at: 179)?.words == 300, "60 seconds qualifies a fresh page")
precondition(paged.drain(at: 239) == nil, "Returning within an opening does not duplicate credit")

var scrolling = BookReadingTracker()
scrolling.update(.visible(page, pace: 100), at: 0)
scrolling.update(.visible(Set(200..<500), pace: 100), at: 30)
precondition(scrolling.drain(at: 60)?.words == 100, "Overlapping words retain their exposure")
precondition(scrolling.drain(at: 90)?.words == 200, "New words qualify on their own clock")

var paused = BookReadingTracker()
paused.update(.visible(Set(150..<300), pace: 100), at: 0)
paused.setActive(false, at: 10)
precondition(paused.drain(at: 200) == nil, "Background or covered time does not count")
paused.setActive(true, at: 200)
precondition(paused.drain(at: 219) == nil)
precondition(paused.drain(at: 220)?.words == 150, "Only text after the landing counts")
paused.update(.visible([300], pace: 250), at: 220)
precondition(paused.drain(at: 222) == nil && paused.drain(at: 223)?.words == 1, "Three-second minimum")

var calibration = BookReadingTracker()
calibration.update(.visible(page, pace: 100), at: 0)
calibration.update(.visible(landing, pace: 250), at: 180)
calibration.update(.visible(page, pace: 100), at: 185)
precondition(calibration.drain(at: 185)?.paceSamples == [100], "Fast navigation cannot calibrate pace")
precondition(BookReadingTracker.calibratedPace(samples: [85, 90, 110, 500], fallback: 100) == 100)
precondition(BookReadingTracker.calibratedPace(samples: [85, 90, 95, 110, 120, 500], fallback: 100) == 95)
print("Book reading tracker checks passed.")
'@

$script = Join-Path ([System.IO.Path]::GetTempPath()) ("book-reading-" + [guid]::NewGuid().ToString() + ".swift")
try {
    @($tracker, $checks) -join "`n`n" | Set-Content -LiteralPath $script -Encoding utf8
    # The optimized Windows interpreter needs this flag to avoid unresolved stack-cookie symbols.
    $swiftOptions = if ($IsWindows -or $env:OS -eq 'Windows_NT') {
        @('-O', '-Xfrontend', '-disable-stack-protector')
    } else {
        @()
    }
    & swift @swiftOptions $script
    if ($LASTEXITCODE -ne 0) { throw "Swift tracker checks exited with $LASTEXITCODE." }
} finally {
    if (Test-Path -LiteralPath $script) { Remove-Item -LiteralPath $script }
}
