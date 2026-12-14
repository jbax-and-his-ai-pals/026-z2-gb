param(
    [switch]$Run,
    [switch]$Clean,
    [switch]$NoStates
)

$ErrorActionPreference = "Stop"

$Root = $PSScriptRoot
$ToolsDir = Join-Path $Root "tools\rgbds"
$RgbAsm = Join-Path $ToolsDir "rgbasm.exe"
$RgbLink = Join-Path $ToolsDir "rgblink.exe"
$RgbFix = Join-Path $ToolsDir "rgbfix.exe"

$BuildDir = Join-Path $Root "build"
$ObjDir = Join-Path $BuildDir "obj"
$RomPath = Join-Path $BuildDir "z2gb.gb"
$SymPath = Join-Path $BuildDir "z2gb.sym"
$MapPath = Join-Path $BuildDir "z2gb.map"

$PlayDir = Join-Path $Root "play"
$PlayRomPath = Join-Path $PlayDir "z2gb.gb"
$PlaySymPath = Join-Path $PlayDir "z2gb.sym"
$PlayCmdPath = Join-Path $PlayDir "play.cmd"

if ($Clean -and (Test-Path $BuildDir)) {
    Remove-Item -Recurse -Force $BuildDir
    Write-Host "Cleaned build directory."
}

if (-not (Test-Path $RgbAsm)) {
    throw "rgbasm.exe not found at $RgbAsm"
}

New-Item -ItemType Directory -Force -Path $ObjDir | Out-Null
New-Item -ItemType Directory -Force -Path $PlayDir | Out-Null

$AsmFiles = Get-ChildItem -Path (Join-Path $Root "src") -Filter "*.asm" -Recurse | Sort-Object FullName
if ($AsmFiles.Count -eq 0) {
    throw "No .asm source files found under src\"
}

$ObjFiles = @()
foreach ($File in $AsmFiles) {
    $RelName = $File.FullName.Substring((Join-Path $Root "src\").Length)
    $ObjName = ($RelName -replace '[\\/]', '_') -replace '\.asm$', '.o'
    $ObjPath = Join-Path $ObjDir $ObjName
    $ObjFiles += $ObjPath

    Write-Host "ASM  $RelName"
    & $RgbAsm -I (Join-Path $Root "src\include\") -Weverything -o $ObjPath $File.FullName
    if ($LASTEXITCODE -ne 0) {
        throw "rgbasm failed on $RelName"
    }
}

Write-Host "LINK z2gb.gb"
& $RgbLink -m $MapPath -n $SymPath -o $RomPath @ObjFiles
if ($LASTEXITCODE -ne 0) {
    throw "rgblink failed"
}

Write-Host "FIX  z2gb.gb"
# -v: validate Nintendo logo + checksums
# -p 0xFF: pad unused ROM space with $FF
# -m 0x1B: MBC5 + RAM + BATTERY
# -r 0x02: 8 KiB SRAM (1 bank, plenty for 3 save slots)
# -t: 15-char ASCII ROM title
& $RgbFix -v -p 0xFF -m 0x1B -r 0x02 -t "ZELDA II GB" $RomPath
if ($LASTEXITCODE -ne 0) {
    throw "rgbfix failed"
}

$VerifyScript = Join-Path $Root "tools\verify_rom.py"
if (Test-Path $VerifyScript) {
    Write-Host "VERIFY z2gb.gb"
    & python $VerifyScript
    if ($LASTEXITCODE -ne 0) {
        throw "verify_rom.py failed"
    }
}

Copy-Item -Force $RomPath $PlayRomPath
Copy-Item -Force $SymPath $PlaySymPath

Write-Host "Built: $RomPath"
Write-Host "Staged: $PlayRomPath"

$MesenExe = Join-Path $Root "tools\mesen\Mesen.exe"
$StateScript = Join-Path $Root "tools\gen_mesen_states.lua"
if (-not $NoStates -and (Test-Path $MesenExe) -and (Test-Path $StateScript)) {
    Write-Host "GEN  Mesen2 save states (z2gb_1..z2gb_9)"
    $StateRunner = Join-Path $BuildDir "gen_mesen_states.lua"
    $LuaRoot = $Root.Replace('\','/')
    New-Item -ItemType Directory -Force (Join-Path $Root "tools\mesen\SaveStates") | Out-Null
    $Lua = "local ROOT = [=[$LuaRoot]=]`n" + (Get-Content -LiteralPath $StateScript -Raw)
    [IO.File]::WriteAllText($StateRunner, $Lua)
    $p = Start-Process -FilePath $MesenExe -ArgumentList "--testrunner `"$PlayRomPath`" `"$StateRunner`"" -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit(45000)) {
        $p.Kill()
        throw "Mesen2 save-state generation timed out"
    }
    if ($p.ExitCode -ne 0) {
        throw "Mesen2 save-state generation failed with exit code $($p.ExitCode)"
    }
}

if ($Run) {
    if (-not (Test-Path $PlayCmdPath)) {
        throw "play.cmd not found at $PlayCmdPath"
    }
    Start-Process -FilePath "cmd.exe" -ArgumentList "/c `"$PlayCmdPath`""
}
