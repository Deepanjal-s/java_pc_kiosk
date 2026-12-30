# Issues 26 and 27: the student window on Windows. No login, nothing is sent anywhere.
param($jarPath)
$ErrorActionPreference = 'Stop'; $script:failed = 0; $java = Join-Path $env:JAVA_HOME 'bin\java.exe'; $jar = (Resolve-Path $jarPath).Path
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
Add-Type -Namespace W -Name U -MemberDefinition '
public delegate bool Cb(IntPtr h, IntPtr l);
[DllImport("user32.dll")] public static extern bool EnumWindows(Cb c, IntPtr l);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
public static System.Collections.Generic.List<IntPtr> Order() { var r = new System.Collections.Generic.List<IntPtr>(); EnumWindows((h, l) => { if (IsWindowVisible(h) && !IsIconic(h)) r.Add(h); return true; }, IntPtr.Zero); return r; }
public static System.Collections.Generic.List<IntPtr> Find(string t) { var r = new System.Collections.Generic.List<IntPtr>(); EnumWindows((h, l) => { var s = new System.Text.StringBuilder(200); GetWindowTextW(h, s, 200); if (s.ToString() == t) r.Add(h); return true; }, IntPtr.Zero); return r; }'
function Wins { ,@([W.U]::Find('Lab Control Student Kiosk')) }
function State { $w = Wins; if (-not $w.Count) { 'none' } else { ($w | ForEach-Object { if (-not [W.U]::IsWindowVisible($_)) { 'hidden' } elseif ([W.U]::IsIconic($_)) { 'taskbar' } elseif ([W.U]::GetForegroundWindow() -eq $_) { 'front' } else { 'open' } }) -join '+' } }
function Owner($h) { $q = 0; [void][W.U]::GetWindowThreadProcessId($h, [ref]$q); (Get-Process -Id $q -ErrorAction SilentlyContinue).Name }
function Above($name) { $o = @([W.U]::Order()); $me = $o.IndexOf((Wins)[0]); $other = -1; for ($i = 0; $i -lt $o.Count; $i++) { if ((Owner $o[$i]) -eq $name) { $other = $i; break } }; Write-Host "INFO | order: kiosk $me, $name $other; Windows says in front: $(Owner ([W.U]::GetForegroundWindow()))"; $me -ge 0 -and $other -ge 0 -and $me -lt $other }
$k = 0; function Open-Kiosk { $script:k++; Start-Process $java -ArgumentList '-jar', "`"$jar`"", '--student' -PassThru -WindowStyle Hidden -RedirectStandardOutput "$env:RUNNER_TEMP\k$k.txt" -RedirectStandardError "$env:RUNNER_TEMP\e$k.txt" }
function Wait-State($want, $s) { for ($i = 0; $i -lt $s * 5; $i++) { if ((State) -in $want) { break }; Start-Sleep -Milliseconds 200 }; State }
function Close-X { [void][W.U]::PostMessageW((Wins)[0], 0x10, [IntPtr]::Zero, [IntPtr]::Zero) }
$a = Open-Kiosk; $s = Wait-State @('front', 'open') 20; Check ($s -in 'front', 'open') 'the window opens' $s
Close-X; Start-Sleep 2; $s = State; Check ($s -eq 'taskbar') '#27 X: the window stays on the taskbar' $s; Check (-not $a.HasExited) 'the kiosk keeps running after X'
Start-Process charmap.exe; Start-Sleep 2
$b = Open-Kiosk; $done = $b.WaitForExit(15000); $s = Wait-State @('front', 'open') 6; Start-Sleep 1; Check $done '#26 the second start ends by itself'; Check ($s -in 'front', 'open' -and (Above 'charmap')) '#26 the first window comes back, above the other program' $s; Check ((Wins).Count -eq 1) '#26 one window' "$((Wins).Count)"
Get-Process charmap | Stop-Process -Force; Start-Sleep 1; Start-Process charmap.exe; Start-Sleep 2; $covered = -not (Above 'charmap'); Check $covered 'the other program now covers the kiosk'
$c = Open-Kiosk; [void]$c.WaitForExit(15000); Start-Sleep 2; Check ((Wins).Count -eq 1 -and -not $a.HasExited -and (Above 'charmap')) '#26 also when it was only covered' "$((Wins).Count) windows"
$a, $b, $c | Where-Object { -not $_.HasExited } | Stop-Process -Force; Start-Sleep 2; $d = Open-Kiosk; $s = Wait-State @('front', 'open') 20; Check ($s -in 'front', 'open') 'after End task it can be started again' $s; Stop-Process $d -Force; Start-Sleep 1
$dir = Join-Path $env:RUNNER_TEMP 'pcmode'; New-Item -ItemType Directory -Force $dir | Out-Null; '{"mode":"LOCKED","blockedApps":[],"blockedSites":[]}' | Set-Content "$dir\policy.json"
$bg = Start-Process $java -ArgumentList '-jar', "`"$jar`"" -WorkingDirectory $dir -PassThru -WindowStyle Hidden; Start-Sleep 4; $e = Open-Kiosk; $s = Wait-State @('front', 'open') 20; Check ($s -in 'front', 'open' -and -not $bg.HasExited) 'the window opens next to the kiosk in the background' $s
$bg, $e | Stop-Process -Force; Get-Process charmap -ErrorAction SilentlyContinue | Stop-Process -Force
exit $script:failed
