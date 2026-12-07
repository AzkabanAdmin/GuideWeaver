param(
    [string]$WowAddOnsPath = "",
    [string]$AddonFolderName = "GuideWeaver"
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

if ([string]::IsNullOrWhiteSpace($WowAddOnsPath)) {
    $candidates = @(
        "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns",
        "D:\World of Warcraft\_forever_\Interface\AddOns",
        "C:\Games\World of Warcraft\_forever_\Interface\AddOns",
        "D:\Games\World of Warcraft\_forever_\Interface\AddOns",
        "C:\Program Files (x86)\World of Warcraft\_classic_era_\Interface\AddOns",
        "D:\World of Warcraft\_classic_era_\Interface\AddOns"
    )
    foreach ($path in $candidates) {
        if (Test-Path $path) {
            $WowAddOnsPath = $path
            break
        }
    }
}

if ([string]::IsNullOrWhiteSpace($WowAddOnsPath) -or -not (Test-Path $WowAddOnsPath)) {
    throw "Could not auto-detect WoW AddOns folder. Pass it explicitly: .\scripts\link-addon.ps1 -WowAddOnsPath 'X:\Path\To\World of Warcraft\_forever_\Interface\AddOns'"
}

# Clean up legacy RXPBestQuest junction if migrating to GuideWeaver
if ($AddonFolderName -ne "RXPBestQuest") {
    $LegacyLink = Join-Path $WowAddOnsPath "RXPBestQuest"
    if (Test-Path $LegacyLink) {
        $legItem = Get-Item $LegacyLink -Force
        if ($legItem.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            Write-Host "Removing legacy junction '$LegacyLink'..." -ForegroundColor Yellow
            $legItem.Delete()
        }
    }
}

$TargetLink = Join-Path $WowAddOnsPath $AddonFolderName

if (Test-Path $TargetLink) {
    $item = Get-Item $TargetLink -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        $existingTarget = $item.Target
        if ($existingTarget -contains $RepoRoot -or $existingTarget -eq $RepoRoot) {
            Write-Host "[OK] Junction already linked: '$TargetLink' -> '$RepoRoot'" -ForegroundColor Green
            exit 0
        }
        Write-Host "Updating existing junction at '$TargetLink'..." -ForegroundColor Yellow
        $item.Delete()
    } else {
        throw "A non-junction folder already exists at '$TargetLink'. Move or remove it first."
    }
}

New-Item -ItemType Junction -Path $TargetLink -Target $RepoRoot | Out-Null
Write-Host "[OK] Linked '$TargetLink' -> '$RepoRoot'" -ForegroundColor Green
