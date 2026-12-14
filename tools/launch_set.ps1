param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('core','villages','palaces','bosses','endgame','busy','encounters','dark_caves','spells')]
    [string]$Set,
    [switch]$ForceRegen,
    [switch]$NoLaunch
)

$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
$RomPath = Join-Path $Root "play\z2gb.gb"
$MesenExe = Join-Path $Root "tools\mesen\Mesen.exe"
$GenScript = Join-Path $Root "tools\gen_state_set.lua"
$CacheRoot = Join-Path $Root "build\state-sets"
$SetDir = Join-Path $CacheRoot $Set
$ActiveFile = Join-Path $CacheRoot "_active_set.txt"
$SaveStatesDir = Join-Path $Root "tools\mesen\SaveStates"

if (-not (Test-Path -LiteralPath $MesenExe)) {
    throw "Emulator not found: $MesenExe"
}
if (-not (Test-Path -LiteralPath $RomPath)) {
    throw "ROM not found: $RomPath. Run .\build.ps1 from the repo root first."
}

$Descriptions = @{
    core = @(
        "F1: North Castle (Starting Palace)",
        "F2: West Hyrule Overworld (outside North Castle)",
        "F3: Rauru Town",
        "F4: Parapa Palace (Palace 1)",
        "F5: Southern West Hyrule (Ruto / Saria / Mido)",
        "F6: Death Mountain Overworld",
        "F7: Midoro Palace (Palace 2)",
        "F8: Island Palace (Palace 3)",
        "F9: Great Palace (Level 8, All Spells)"
    )
    villages = @(
        "F1: North Castle (Starting Altar)",
        "F2: Rauru Town (Shield Spell)",
        "F3: Ruto Town (Jump Spell / Trophy)",
        "F4: Saria Town (Life Spell / Mirror)",
        "F5: Mido Town (Fairy Spell / Downthrust)",
        "F6: Nabooru Town (Fire Spell / Water)",
        "F7: Darunia Town (Reflect Spell / Upthrust)",
        "F8: New Kasuto (Spell / Magic Key)",
        "F9: Old Kasuto (Thunder Spell)"
    )
    palaces = @(
        "F1: Palace 1 - Parapa Palace (Entrance)",
        "F2: Palace 2 - Midoro Palace (Entrance)",
        "F3: Palace 3 - Island Palace (Entrance)",
        "F4: Palace 4 - Maze Palace (Entrance)",
        "F5: Palace 5 - Ocean Palace (Entrance)",
        "F6: Palace 6 - Three-Eye Rock Palace (Entrance)",
        "F7: Great Palace (Entrance)",
        "F8: Palace 1 - Central Hall (Room 2, Elevator & Iron Knuckle)",
        "F9: Palace 6 - Deep Corridor / False Wall (Room 12)"
    )
    bosses = @(
        "F1: Palace 1 Boss - Horsehead (Room 13)",
        "F2: Palace 2 Boss - Helmethead (Room 20)",
        "F3: Palace 3 Boss - Rebonack (Room 14)",
        "F4: Palace 4 Boss - Carock (Room 20)",
        "F5: Palace 5 Boss - Gooma (Room 27)",
        "F6: Palace 6 Boss - Barba (Room 26)",
        "F7: Great Palace - Thunderbird (Room 53)",
        "F8: Great Palace - Dark Link (Room 54)",
        "F9: Triforce of Courage - Zelda Awakens!"
    )
    endgame = @(
        "F1: Old Kasuto (Before Thunder Spell)",
        "F2: Valley of Death (East Hyrule Great Palace approach)",
        "F3: Great Palace - Entrance (Level 8, All Spells)",
        "F4: Great Palace - Deep Hall (Fokka & Wizrobes, Room 40)",
        "F5: Great Palace - Thunderbird (Room 53)",
        "F6: Great Palace - Dark Link (Room 54)",
        "F7: Triforce of Courage - Zelda Awakens!",
        "F8: East Hyrule - Post-Clear / NG+ Overworld",
        "F9: North Castle - Post-Clear Replay"
    )
    busy = @(
        "F1: Palace 1 - Multi-Enemy Hall (Room 5)",
        "F2: Palace 3 - Busy Corridor (Room 8)",
        "F3: Palace 5 - Lava & Enemies (Room 15)",
        "F4: Great Palace - Fokka & Wizrobe Hall (Room 40)",
        "F5: Saria Town - Busy Street (Room 1)",
        "F6: Nabooru Town - Main Street (Room 1)",
        "F7: New Kasuto - Town Street (Room 1)",
        "F8: East Hyrule - Valley of Death Biome (Room 42)",
        "F9: Death Mountain - Overworld Crossroads (10, 34)"
    )
    encounters = @(
        "F1: West Hyrule - Weak Forest / Road Biome (Room 6)",
        "F2: West Hyrule - Hard Swamp Biome (Room 13)",
        "F3: West Hyrule - Fairy Clearing (Room 5)",
        "F4: West Hyrule - Secret 50-EXP P-Bag Forest (Room 11)",
        "F5: West Hyrule - Secret 100-EXP P-Bag Forest (Room 12)",
        "F6: East Hyrule - Desert 500-EXP P-Bag (Room 30)",
        "F7: East Hyrule - Valley of Death 500-EXP P-Bag (Room 42)",
        "F8: East Hyrule - Lava / AruLowder Biome (Room 41)",
        "F9: Maze Island - Overworld (Palace 4 approach)"
    )
    dark_caves = @(
        "F1: Unlit Cave WITHOUT Candle (Parapa Cave, Room 0)",
        "F2: Lit Cave WITH Candle (Parapa Cave, Room 0)",
        "F3: Death Mountain - Hammer Cave (Room 39)",
        "F4: West Hyrule - Bagu's Cabin (21, 46)",
        "F5: West Hyrule - King's Tomb (50, 58)",
        "F6: East Hyrule - River Devil + Flute Spot (25, 30)",
        "F7: East Hyrule - Boots Shoal Walk to Palace 5 (62, 30)",
        "F8: New Kasuto - Magic Key Hidden Basement (Room 2)",
        "F9: West Hyrule - Lost Woods (Room 6)"
    )
    spells = @(
        "F1: Level 8 Link - Palace 1 Entrance (All 8 Spells + Thrusts)",
        "F2: Palace 1 Boss - Horsehead (Jump / Shield / Downthrust)",
        "F3: Palace 4 Boss - Carock (Reflect Spell)",
        "F4: Great Palace - Thunderbird (Thunder + Jump / Shield)",
        "F5: Great Palace - Dark Link (Full Combat Kit)",
        "F6: New Kasuto - Hidden Room (Test Spell)",
        "F7: East Hyrule - Fairy Clearing (Fairy / Life)",
        "F8: Mido Town - Downthrust Sword Master",
        "F9: Darunia Town - Upthrust Sword Master"
    )
}

New-Item -ItemType Directory -Force -Path $SetDir | Out-Null
New-Item -ItemType Directory -Force -Path $SaveStatesDir | Out-Null

$RomTime = (Get-Item -LiteralPath $RomPath).LastWriteTimeUtc
$FirstState = Join-Path $SetDir "z2gb_1.mss"
$NeedGen = $ForceRegen -or (-not (Test-Path -LiteralPath $FirstState))
if (-not $NeedGen) {
    $StateTime = (Get-Item -LiteralPath $FirstState).LastWriteTimeUtc
    $ScriptTime = (Get-Item -LiteralPath $GenScript).LastWriteTimeUtc
    if ($StateTime -lt $RomTime -or $StateTime -lt $ScriptTime) {
        $NeedGen = $true
    }
}

if ($NeedGen) {
    Write-Host "Generating save states for set '$Set'..."
    [System.IO.File]::WriteAllText($ActiveFile, $Set, [System.Text.Encoding]::ASCII)
    $p = Start-Process -FilePath $MesenExe -ArgumentList "--testrunner `"$RomPath`" `"$GenScript`"" -Wait -PassThru -NoNewWindow
    if ($p.ExitCode -ne 0) {
        throw "Mesen2 save-state generation failed for set '$Set' (exit code $($p.ExitCode))"
    }
} else {
    Write-Host "Using cached save states for set '$Set'."
}

Get-ChildItem -LiteralPath $SaveStatesDir -Filter "z2gb_*.mss" -ErrorAction SilentlyContinue | Remove-Item -Force
Copy-Item -Path (Join-Path $SetDir "z2gb_*.mss") -Destination $SaveStatesDir -Force

Write-Host ""
Write-Host "=== Zelda II GB Save-State Set: $Set (Press F1-F9 in Mesen2) ==="
foreach ($line in $Descriptions[$Set]) {
    Write-Host "  $line"
}
Write-Host ""

if (-not $NoLaunch) {
    Start-Process -FilePath $MesenExe -ArgumentList "`"$RomPath`""
}
