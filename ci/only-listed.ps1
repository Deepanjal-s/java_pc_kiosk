# Issue 11: only listed apps are closed, Windows' own programs are not logged. No login, nothing is sent anywhere.
param($jarPath)
$ErrorActionPreference = 'Stop'
$java = Join-Path $env:JAVA_HOME_17_X64 'bin\java.exe'; $jar = (Resolve-Path $jarPath).Path; $script:failed = 0
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
function Alive($n) { [bool](Get-Process -Name $n -ErrorAction SilentlyContinue) }
$bin = 'C:\probe'; New-Item -ItemType Directory -Force $bin | Out-Null
'class P { static void Main() { System.Threading.Thread.Sleep(60000); } }' | Set-Content "$bin\p.cs"
foreach ($n in 'sysprobe', 'userprobe', 'bothprobe', 'notepad++') { & "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe "/out:$bin\$n.exe" "$bin\p.cs"; if ($LASTEXITCODE) { exit 1 } }
function As-System($n) { Register-ScheduledTask -TaskName $n -Force -Action (New-ScheduledTaskAction -Execute "$bin\$n.exe") -Principal (New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount) | Out-Null; Start-ScheduledTask $n }
function Run($name, $policy, [scriptblock]$during) {
  $dir = Join-Path $env:RUNNER_TEMP $name; New-Item -ItemType Directory -Force $dir | Out-Null
  if ($policy) { $policy | Set-Content "$dir\policy.json" }
  $i = [Diagnostics.ProcessStartInfo]::new('cmd.exe', "/s /c `"`"$java`" -jar `"$jar`" --cli > out.txt 2>&1`""); $i.WorkingDirectory = $dir; $i.RedirectStandardInput = $true; $i.UseShellExecute = $false
  $p = [Diagnostics.Process]::Start($i); Start-Sleep 2; $p.StandardInput.WriteLine('start'); $p.StandardInput.Flush(); Start-Sleep 5
  & $during
  Get-Process java -ErrorAction SilentlyContinue | Where-Object Path -eq $java | Stop-Process -Force; Start-Sleep 1
  $script:text = Get-Content "$dir\out.txt" -Raw; $script:file = "$dir\policy.json"
}
function Edge { Start-Process msedge.exe -ArgumentList '--no-first-run', 'about:blank' }
function Close-Edge { Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 1 }
Close-Edge

Run 'empty' '{"mode":"LOCKED","blockedApps":[],"blockedSites":[]}' {
  Edge; As-System sysprobe; As-System bothprobe; Start-Process "$bin\userprobe.exe"; Start-Process "$bin\bothprobe.exe"; Start-Sleep 9
  Check (Alive msedge) 'empty list: Edge stays open'
  Check ((Alive sysprobe) -and (Alive userprobe)) 'both test programs run'
  & $java "$PSScriptRoot\Owners.java" | Select-String 'probe|svchost|msedge' | Select-Object -First 14 | ForEach-Object { Write-Host $_ }
  Get-Process sysprobe, userprobe, bothprobe, explorer, svchost, java -ErrorAction SilentlyContinue | Group-Object Name, SessionId | ForEach-Object { Write-Host "SESSION | $($_.Name)" }; Write-Host "SESSION | me $((Get-Process -Id $PID).SessionId)"
}
Close-Edge
Check ($text -notmatch '\[BLOCKED\]') 'empty list: nothing is logged as blocked'
Check ($text -match '\[OPENED\].*\(msedge\.exe\)') 'Edge is logged as opened'
Check ($text -notmatch 'sysprobe') 'a program Windows itself runs is not logged'
Check ($text -match '\[OPENED\].*\(userprobe\.exe\)') 'the same program run by a person is logged'
Check ($text -match '\[OPENED\].*\(bothprobe\.exe\)') 'run by both: logged'
Check ($text -notmatch 'Error in') 'no errors'

Run 'listed' '{"mode":"LOCKED","blockedApps":["msedge.exe","notepad++.exe"],"blockedSites":[]}' {
  Start-Process notepad.exe; Start-Process "$bin\notepad++.exe"; Edge; Start-Sleep 9
  Check (-not (Alive msedge)) 'Edge on the list: closed'
  Check (-not (Alive 'notepad++')) 'Notepad++ on the list: closed'
  Check (Alive notepad) 'Notepad is not on the list: stays open'
}
Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force; Close-Edge
Run 'new' $null { Edge; Start-Sleep 8; Check (-not (Alive msedge)) 'no policy.json yet: Edge is closed, as before' }
Check ((Get-Content $file -Raw) -match 'msedge\.exe') 'the new policy.json lists Edge'
exit $script:failed
