param([string]$Script = "palace_regression.lua")
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot
$dir = Join-Path $root "build/parity-review"
New-Item -ItemType Directory -Force "$dir/play" | Out-Null
Copy-Item "$root/build/z2gb.gb" "$dir/play/palace-review.gb" -Force
Copy-Item "$root/build/z2gb.sym" "$dir/play/z2gb.sym" -Force
$script = Get-Content "$PSScriptRoot/$Script" -Raw
$script.Replace('local base = "build/parity-review/"', ('local base = [=[' + $dir.Replace('\','/') + '/]=]')) | Set-Content "$dir/test.lua" -Encoding ascii
Remove-Item "$root/tools/mesen/Saves/palace-review.srm" -ErrorAction SilentlyContinue # every check starts from blank SRAM
Set-Content "$dir/audit.txt" "Test did not start"
$p = Start-Process "$root/tools/mesen/Mesen.exe" -ArgumentList "--testrunner `"$dir/play/palace-review.gb`" `"$dir/test.lua`"" -WindowStyle Hidden -PassThru
if (!$p.WaitForExit(120000)) {
    $p.Kill()
    throw "Mesen test timed out"
}
Get-Content "$dir/audit.txt"
if ($p.ExitCode -ne 0 -or (Get-Content "$dir/audit.txt" -Tail 1) -ne 'Failures 0') { throw "Palace regression checks failed" }
