# The PC's own blocked list with real Windows apps. No login, nothing is sent anywhere.
param($jarPath)
$ErrorActionPreference = 'Stop'
$java = Join-Path $env:JAVA_HOME_17_X64 'bin\java.exe'; $jar = (Resolve-Path $jarPath).Path
$script:failed = 0
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
function Alive($n) { [bool](Get-Process -Name $n -ErrorAction SilentlyContinue) }
function Stop-App($n) { Get-Process -Name $n -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; for ($i = 0; $i -lt 50 -and (Alive $n); $i++) { Start-Sleep -Milliseconds 200 } }
function Wait-For([scriptblock]$t, $max) { $w = [Diagnostics.Stopwatch]::StartNew(); while ($w.Elapsed.TotalSeconds -lt $max) { if (& $t) { return [math]::Round($w.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 200 }; return $null }
$dir = Join-Path $env:RUNNER_TEMP 'pc'; New-Item -ItemType Directory -Force $dir | Out-Null; $out = Join-Path $dir 'out.txt'
'{"mode":"LOCKED","blockedApps":["notepad.exe"],"blockedSites":[]}' | Set-Content (Join-Path $dir 'policy.json')
function Text { $s = [IO.File]::Open($out, 'Open', 'Read', 'ReadWrite'); $r = [IO.StreamReader]::new($s); $x = $r.ReadToEnd(); $r.Dispose(); $x }
Stop-App notepad; Stop-App charmap
$i = [Diagnostics.ProcessStartInfo]::new('cmd.exe', "/s /c `"`"$java`" -jar `"$jar`" --cli > out.txt 2>&1`""); $i.WorkingDirectory = $dir; $i.RedirectStandardInput = $true; $i.UseShellExecute = $false
$p = [Diagnostics.Process]::Start($i); Start-Sleep 2; $p.StandardInput.WriteLine('start'); $p.StandardInput.Flush(); Start-Sleep 5
Check ((Text).Contains('Monitoring started')) 'monitor starts on Windows'
Start-Process charmap.exe; Start-Process notepad.exe
if ($null -eq (Wait-For { Alive notepad } 8)) { Check $false 'Notepad opened' } else { $t = Wait-For { -not (Alive notepad) } 12; Check ($null -ne $t) 'blocked Notepad is closed' "$t s" }
Start-Process notepad.exe; Start-Sleep -Milliseconds 700; $t = Wait-For { -not (Alive notepad) } 12; Check ($null -ne $t) 'closed again when reopened' "$t s"
Start-Sleep 3; Check (Alive charmap) 'an allowed app stays open'
Check ((Text) -match '\[OPENED\].*charmap\.exe') 'the allowed app is seen'; Check ((Text) -match '\[BLOCKED\].*notepad\.exe') 'the block is written down'
Check (-not ((Text) -match 'Error in')) 'no errors'
Write-Host 'Apps seen as opened:' (([regex]::Matches((Text), '\[OPENED\][^\r\n]*?\(([^)]*)\)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique) -join ', ')
Get-Process java -ErrorAction SilentlyContinue | Where-Object Path -eq $java | Stop-Process -Force; Stop-App charmap
exit $script:failed
