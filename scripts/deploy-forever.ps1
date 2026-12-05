param(
    [string]$WowForeverAddOns = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns",
    [switch]$CopyMode
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Target = Join-Path $WowForeverAddOns "EverythingStatsForNerds"

if (-not (Test-Path $WowForeverAddOns)) {
    Write-Error "WoW Forever AddOns directory not found: $WowForeverAddOns"
    exit 1
}

if (Test-Path $Target) {
    $item = Get-Item $Target -Force
    if ((-not $CopyMode) -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        $existingTarget = ($item.Target | Select-Object -First 1)
        if ($existingTarget -eq $RepoRoot) {
            Write-Host "Existing junction found at $Target -> $RepoRoot — keeping it in place." -ForegroundColor Green
            exit 0
        }
        Write-Host "Removing junction pointing elsewhere ($existingTarget)..." -ForegroundColor Yellow
        Remove-Item -Path $Target -Force
    } else {
        Write-Host "Removing existing folder/junction at $Target..." -ForegroundColor Yellow
        Remove-Item -Path $Target -Recurse -Force
    }
}

if ($CopyMode) {
    Write-Host "Copying addon files to $Target..." -ForegroundColor Cyan
    New-Item -ItemType Directory -Path $Target -Force | Out-Null
    $exclude = @(".git", "scripts", ".agents")
    Get-ChildItem -Path $RepoRoot | Where-Object { $exclude -notcontains $_.Name } | ForEach-Object {
        Copy-Item -Path $_.FullName -Destination $Target -Recurse -Force
    }
    Write-Host "Copied successfully! Use /reload in WoW Forever." -ForegroundColor Green
} else {
    Write-Host "Creating directory junction: $Target -> $RepoRoot" -ForegroundColor Cyan
    New-Item -ItemType Junction -Path $Target -Target $RepoRoot | Out-Null
    Write-Host "Junction created! Changes in $RepoRoot are now live on /reload in WoW Forever." -ForegroundColor Green
}
