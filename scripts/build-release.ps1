$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$TocPath = Join-Path $RepoRoot "GuideWeaver.toc"
$TocLines = Get-Content $TocPath

$Version = "1.3.0"
foreach ($line in $TocLines) {
    if ($line -match "^##\s*Version:\s*(.+)$") {
        $Version = $Matches[1].Trim()
        break
    }
}

$DistDir = Join-Path $RepoRoot "dist"
New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
$ZipPath = Join-Path $DistDir "GuideWeaver-v$Version.zip"
if (Test-Path $ZipPath) {
    Remove-Item $ZipPath -Force
}

$IncludeRelPaths = @(
    "GuideWeaver.toc",
    "Core.lua",
    "Reliability.lua",
    "Settings.lua",
    "GuideStepIndex.lua",
    "PayoffAnalyzer.lua",
    "ChainResolver.lua",
    "DungeonPrep.lua",
    "ExcursionManager.lua",
    "ChapterBridge.lua",
    "WorthEvaluator.lua",
    "RoutePlanner.lua",
    "StepSynthesizer.lua",
    "Injector.lua",
    "UI.lua",
    "Media/icon.png"
)

$fs = [System.IO.File]::Open($ZipPath, [System.IO.FileMode]::CreateNew)
try {
    $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        foreach ($rel in $IncludeRelPaths) {
            $srcFile = Join-Path $RepoRoot ($rel -replace "/", "\")
            if (-not (Test-Path $srcFile)) {
                throw "Missing required addon file: $srcFile"
            }
            # Always use POSIX forward slashes inside the zip so CurseForge Linux unpackers validate cleanly
            $entryName = "GuideWeaver/" + $rel
            [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip,
                $srcFile,
                $entryName,
                [System.IO.Compression.CompressionLevel]::Optimal
            ) | Out-Null
        }
    } finally {
        $zip.Dispose()
    }
} finally {
    $fs.Dispose()
}

Write-Host "[OK] Built CurseForge package: $ZipPath" -ForegroundColor Green
