<#
.SYNOPSIS
    Runs Osso/wow-ui-sim (WoW Forever) against EverythingStatsForNerds.

.DESCRIPTION
    Creates/reuses a directory junction so wow-sim sees the repository under
    <root>/EverythingStatsForNerds/EverythingStatsForNerds.toc, then forwards
    the requested command to wow-sim.exe.

.EXAMPLE
    .\scripts\wow-sim.ps1 lua-errors
    .\scripts\wow-sim.ps1 run-tests EverythingStatsForNerds
    .\scripts\wow-sim.ps1 screenshot -o screenshot.webp
    .\scripts\wow-sim.ps1 dump-tree
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [switch]$NoSavedVars,
    [switch]$NoSound = $true,
    [switch]$AllowVersionMismatch = $true,
    [string]$WowSimBin = $(if ($env:WOW_SIM_BIN) { $env:WOW_SIM_BIN } else { "E:\projects\wow-addons\WowSim\wow-sim.exe" }),
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$SimArgs
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $WowSimBin)) {
    throw "wow-sim binary not found at '$WowSimBin'. Set WOW_SIM_BIN or extract wow-ui-sim into E:\projects\wow-addons\WowSim."
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$simAddonsRoot = Join-Path $env:TEMP "esfn-sim-addons"
$addonLink = Join-Path $simAddonsRoot "EverythingStatsForNerds"

if (-not (Test-Path $simAddonsRoot)) {
    New-Item -ItemType Directory -Force -Path $simAddonsRoot | Out-Null
}

if (-not (Test-Path $addonLink)) {
    cmd /c mklink /J "`"$addonLink`"" "`"$repoRoot`"" | Out-Null
}

if ($NoSound) {
    $env:WOW_SIM_NO_SOUND = "1"
}

$argsList = @("--addons-path", $simAddonsRoot)
if ($AllowVersionMismatch) {
    $argsList += "--allow-ui-version-mismatch"
}
if ($NoSavedVars) {
    $argsList += "--no-saved-vars"
}
if ($SimArgs -and $SimArgs.Count -gt 0) {
    $argsList += $SimArgs
} else {
    $argsList += "lua-errors"
}

& $WowSimBin @argsList
exit $LASTEXITCODE
