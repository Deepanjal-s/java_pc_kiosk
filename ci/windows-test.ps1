# Runs the real kiosk against real Windows apps. Prints fixed lines only: the kiosk's own output stays in a temporary
# file, and only the number of times a known sentence appears in it is used.
# The teacher's side waits for each step in the database before it changes a rule.
$ErrorActionPreference = 'Stop'
$java = Join-Path $env:JAVA_HOME_17_X64 'bin\java.exe'
$jar = (Resolve-Path 'target\LabControlStudentAgent-1.0.0.jar').Path
$rows = [Collections.Generic.List[string]]::new()
function Result($state, $what, $detail = '') { $line = "$state | $what | $detail"; $rows.Add($line); Write-Host $line }
function Check($ok, $what, $detail = '') { Result $(if ($ok) { 'PASS' } else { 'FAIL' }) $what $detail }
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Fg {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public static int Pid() { int p; GetWindowThreadProcessId(GetForegroundWindow(), out p); return p; }
}
'@
function Alive($n) { [bool](Get-Process -Name $n -ErrorAction SilentlyContinue) }
# Waits until the app is really gone: a window that is still closing must not look like one the kiosk closed.
function Stop-App($n) {
  Get-Process -Name $n -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  for ($i = 0; $i -lt 50 -and (Alive $n); $i++) { Start-Sleep -Milliseconds 200 }
}
function Front($n) {
  $p = Get-Process -Name $n -ErrorAction SilentlyContinue | Where-Object MainWindowHandle -ne 0 | Select-Object -First 1
  if ($p) { [void](New-Object -ComObject WScript.Shell).AppActivate($p.Id); [void][Fg]::SetForegroundWindow($p.MainWindowHandle) }
}
function Is-Front($n) { $p = Get-Process -Id ([Fg]::Pid()) -ErrorAction SilentlyContinue; $p -and $p.Name -eq $n }
function Start-Kiosk($dir, $what) {
  New-Item -ItemType Directory -Force $dir | Out-Null
  $i = [Diagnostics.ProcessStartInfo]::new('cmd.exe', "/s /c `"`"$java`" -jar `"$jar`" $what > out.txt 2>&1`"")
  $i.WorkingDirectory = $dir; $i.RedirectStandardInput = $true; $i.UseShellExecute = $false
  $p = [Diagnostics.Process]::Start($i)
  [pscustomobject]@{ P = $p; Out = Join-Path $dir 'out.txt' }
}
function Send($k, $text) { $k.P.StandardInput.WriteLine($text); $k.P.StandardInput.Flush() }
function Count($k, $text) {
  $s = [IO.File]::Open($k.Out, 'Open', 'Read', 'ReadWrite'); $r = [IO.StreamReader]::new($s); $all = $r.ReadToEnd(); $r.Dispose()
  ([regex]::Matches($all, [regex]::Escape($text))).Count
}
function Wait-For([scriptblock]$test, $max) {
  $w = [Diagnostics.Stopwatch]::StartNew()
  while ($w.Elapsed.TotalSeconds -lt $max) { if (& $test) { return [math]::Round($w.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 300 }
  return $null
}
function Wait-Closed($n, $max) { if (-not (Alive $n)) { Start-Process "$n.exe" }; if ($null -eq (Wait-For { Alive $n } 8)) { return 0 }; Wait-For { -not (Alive $n) } $max }
# Allowed again: it stays open for 7 seconds, longer than three of the kiosk's checks.
function Wait-Stays($n, $max) {
  $w = [Diagnostics.Stopwatch]::StartNew()
  while ($w.Elapsed.TotalSeconds -lt $max) {
    Stop-App $n; Start-Sleep 1; $at = [math]::Round($w.Elapsed.TotalSeconds, 1); Start-Process "$n.exe"; Start-Sleep 7
    if (Alive $n) { return $at }
  }
  return $null
}
function Stop-Kiosk($k) { Get-Process java -ErrorAction SilentlyContinue | Where-Object Path -eq $java | Stop-Process -Force; [void]$k.P.WaitForExit(5000) }
$spool = Join-Path $env:LOCALAPPDATA 'LabControlStudentAgent\pending'
function Spool($ext) { @(Get-ChildItem $spool -Recurse -File -Filter "*$ext" -ErrorAction SilentlyContinue).Count }
$second = if (Get-Command mspaint.exe -ErrorAction SilentlyContinue) { 'mspaint' } else { 'msedge' }
$app2 = @{ mspaint = 'Paint'; msedge = 'Microsoft Edge' }[$second]
$other = 'charmap'
Write-Host "Windows: $((Get-CimInstance Win32_OperatingSystem).Caption). Session $((Get-Process -Id $PID).SessionId). Second app: $second."
$secrets = @('SUPABASE_URL','SUPABASE_PUBLISHABLE_KEY','SUPABASE_KIOSK_EMAIL','SUPABASE_KIOSK_PASSWORD','KIOSK_PC_NAME','T_CODE','T_ROLL','T_NAME') | Where-Object { -not [Environment]::GetEnvironmentVariable($_) }
if ($secrets) { Write-Host "Missing settings: $($secrets.Count)"; exit 1 }

# --- A. The PC's own blocked list (command line mode) ---
$dir = Join-Path $env:RUNNER_TEMP 'a'; New-Item -ItemType Directory -Force $dir | Out-Null
'{"mode":"LAB","blockedApps":[],"blockedSites":[]}' | Set-Content (Join-Path $dir 'policy.json')
Stop-App notepad; Stop-App $second; Stop-App msedge
$k = Start-Kiosk $dir '--cli'
Check ($null -ne (Wait-For { (Test-Path $k.Out) -and (Count $k 'Lab Control CLI Started') } 20)) 'A1 kiosk starts'
Check ((Count $k 'Supabase logging disabled') -eq 0) 'A2 kiosk accepts its settings'
Send $k 'start'; Start-Sleep 8
Start-Process notepad.exe
$t = Wait-For { Count $k '[OPENED] Notepad' } 20; Check ($null -ne $t) 'A3 Notepad is detected' "$t s"
if ($second -ne 'msedge') { Start-Process "$second.exe"; $t = Wait-For { Count $k "[OPENED] $app2" } 20; Check ($null -ne $t) "A4 $app2 is detected" "$t s" }
Check (Alive notepad) 'A5 an app that is not blocked stays open'
Send $k 'block-app notepad.exe'
$t = Wait-For { -not (Alive notepad) } 20; Check ($null -ne $t) 'A6 Notepad is closed after it is blocked' "$t s"
$n = Count $k '[BLOCKED] Notepad'; Result 'INFO' 'A7 BLOCKED entries for the Notepad that was already open' "$n"
Start-Sleep 5
$t = Wait-Closed notepad 20; Check ($null -ne $t) 'A8 Notepad opened again is closed again' "$t s"
Check ($null -ne (Wait-For { (Count $k '[BLOCKED] Notepad') -gt $n } 8)) 'A9 that attempt is logged as BLOCKED'
if ($second -ne 'msedge') { Check (Alive $second) "A10 $app2 is left alone" }
Start-Process msedge.exe 'about:blank'; $up = Wait-For { Alive msedge } 10
$t = Wait-For { -not (Alive msedge) } 20; Result 'INFO' 'A11 Edge closed although nobody blocked it (built into the code)' "opened: $($null -ne $up), closed: $($null -ne $t), BLOCKED entries: $(Count $k '[BLOCKED] Microsoft Edge')"
$t = Wait-For { (Spool '.json') -eq 0 } 30; Check ($null -ne $t -and (Spool '.rejected') -eq 0) 'A12 the server accepted every log' "$(Spool '.rejected') refused"
Stop-Kiosk $k; Stop-App notepad
Start-Process notepad.exe; Start-Sleep 8; Result 'INFO' 'A13 Notepad stays open once the kiosk is ended in Task Manager' $(if (Alive notepad) { 'yes' } else { 'no' })
Stop-App notepad; Stop-App $second; Stop-App msedge

# --- B. A class run by the teacher (the teacher acts from another computer during this part) ---
$k = Start-Kiosk (Join-Path $env:RUNNER_TEMP 'b') '--cli'
[void](Wait-For { (Test-Path $k.Out) -and (Count $k 'Lab Control CLI Started') } 20)
$no = 'do not match a student'
Send $k "join-class $env:T_CODE NO-SUCH-NUMBER $env:T_NAME"; Check ($null -ne (Wait-For { (Count $k $no) -eq 1 } 15)) 'B1 unknown admission number is refused'
Send $k "join-class $env:T_CODE $env:T_ROLL Somebody Else"; Check ($null -ne (Wait-For { (Count $k $no) -eq 2 } 15)) 'B2 wrong name is refused'
Send $k "join-class $env:T_CODE $env:T_ROLL $env:T_NAME"; $j = Wait-For { Count $k 'Class joined.' } 15; Check ($null -ne $j) 'B3 the right student joins'
if ($null -ne $j) {
  $t = Wait-Closed notepad 40; Check ($null -ne $t -and $t -gt 0) 'B3a a new class closes Notepad before the teacher sets any rule (allow list)'
  $t = Wait-Stays notepad 90; Check ($null -ne $t) 'B3b Notepad stays open after the teacher changes to a block list'; Stop-App notepad; Start-Sleep 5
  Start-Process notepad.exe; [void](Wait-For { Alive notepad } 8); Start-Sleep 1; Front notepad
  $f = 0; 1..10 | ForEach-Object { Start-Sleep 1; if (Is-Front notepad) { $f++ } }; Stop-App notepad
  Check ($f -ge 8) 'B4 Notepad can be in front on this machine' "$f of 10 s"
  $t = Wait-Closed notepad 150; Check ($null -ne $t -and $t -gt 0) 'B5 Notepad is closed after the teacher blocks it' "open for $t s"
  $t = Wait-Stays notepad 150; Check ($null -ne $t) 'B6 Notepad stays open after the teacher allows it'; Stop-App notepad
  Start-Process "$other.exe"; Start-Sleep 2; Front $other; Start-Sleep 8; Result 'INFO' "B7 an app outside the list was open and in front ($other)" "$(Is-Front $other)"; Stop-App $other
  # Offline: only this Java program loses the network.
  $lost = Count $k 'temporarily unavailable'
  Set-NetFirewallProfile -All -Enabled True
  New-NetFirewallRule -DisplayName kiosk-offline -Direction Outbound -Program $java -Action Block | Out-Null
  Start-Sleep 15; Start-Process notepad.exe; [void](Wait-For { Alive notepad } 8); Start-Sleep 1; Front notepad; Start-Sleep 9; Stop-App notepad; Start-Sleep 20
  $waiting = Spool '.json'; $off = (Count $k 'temporarily unavailable') -gt $lost
  Remove-NetFirewallRule -DisplayName kiosk-offline
  if ($off) { Check ($waiting -gt 0) 'B8 offline: the log waits on the PC' "$waiting waiting" } else { Result 'SKIP' 'B8 offline: the network could not be cut' }
  $t = Wait-For { (Spool '.json') -eq 0 } 60; Check ($null -ne $t -and (Spool '.rejected') -eq 0) 'B9 back online: the log is sent' "$t s, $(Spool '.rejected') refused"
  $t = Wait-Closed notepad 200; Check ($null -ne $t -and $t -gt 0) 'B10 Notepad is blocked again' "open for $t s"
  $t = Wait-For { Count $k 'Class ended.' } 60; Check ($null -ne $t) 'B11 the kiosk sees that the teacher ended the class'
  $t = Wait-Stays notepad 40; Check ($null -ne $t) 'B12 Notepad stays open after the class'
}
Stop-Kiosk $k; Stop-App notepad

# --- C. The student window ---
$k = Start-Kiosk (Join-Path $env:RUNNER_TEMP 'c') '--student'
$t = Wait-For { Get-Process java -ErrorAction SilentlyContinue | Where-Object MainWindowTitle -eq 'Lab Control Student Kiosk' } 30
Check ($null -ne $t) 'C1 the student window opens'
Stop-Kiosk $k
Remove-Item -Recurse -Force (Join-Path $env:RUNNER_TEMP 'a'), (Join-Path $env:RUNNER_TEMP 'b'), (Join-Path $env:RUNNER_TEMP 'c') -ErrorAction SilentlyContinue
"## Kiosk on Windows`n`n| Result | Test | Detail |`n|---|---|---|`n" + (($rows | ForEach-Object { "| $_ |" }) -join "`n") | Add-Content $env:GITHUB_STEP_SUMMARY
$bad = @($rows | Where-Object { $_ -like 'FAIL*' }).Count; Write-Host "Failed: $bad"; if ($bad) { exit 1 }
