# Issue 8: a new installation blocks nothing, and Edge follows the class. The class service is a stand-in on this machine.
param($zip, $jarPath)
$ErrorActionPreference = 'Stop'; $script:failed = 0; $n = 'LabControlStudentAgent'; $bin = Join-Path $env:JAVA_HOME_17_X64 'bin'; $java = Join-Path $bin 'java.exe'; $jar = (Resolve-Path $jarPath).Path
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
function Alive($p) { [bool](Get-Process $p -ErrorAction SilentlyContinue) }
function Edge { Start-Process msedge.exe -ArgumentList '--no-first-run', 'about:blank' }
function Close-All { Get-Process msedge, notepad -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 1 }
function Closed($p, $s) { $w = [Diagnostics.Stopwatch]::StartNew(); while ($w.Elapsed.TotalSeconds -lt $s) { if (-not (Alive $p)) { return [math]::Round($w.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 200 }; $null }
Close-All
$src = 'C:\kiosk-setting'; Expand-Archive (Resolve-Path $zip) $src
$out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$src\scripts\install-windows-service.ps1" 2>&1 | Out-String); Check ($LASTEXITCODE -eq 0 -and (Alive $n)) 'installed, and the installed kiosk runs'
$policy = Get-Content "$env:ProgramFiles\$n\policy.json" -Raw | ConvertFrom-Json; Check (@($policy.blockedApps).Count -eq 0) 'new policy.json has an empty list' "$($policy.blockedApps)"
Check ($out -match 'Blocked by policy.json: nothing') 'the installer says that nothing is blocked'
Edge; Start-Sleep 9; Check (Alive msedge) 'no class: Edge stays open with the installed kiosk'; Close-All

# The installed kiosk keeps running next to the class.
$dir = Join-Path $env:RUNNER_TEMP 'cls'; New-Item -ItemType Directory -Force $dir | Out-Null; $script:v = 0
function Rule($mode, $names) { $script:v++; $rule = @{ active = $true; version = $script:v; lease_seconds = 60; blocked = @($names) }; if ($mode) { $rule.mode = $mode }; ConvertTo-Json -Compress $rule | Set-Content -NoNewline "$dir/rule.json" }
function Status { for ($i = 0; $i -lt 100; $i++) { $m = [regex]::Matches("$(Get-Content "$dir/requests.txt" -Raw -ErrorAction SilentlyContinue)", 'kiosk_heartbeat (\{.*\})') | ForEach-Object { $_.Groups[1].Value | ConvertFrom-Json } | Where-Object p_applied -eq $v | Select-Object -Last 1; if ($m) { return $m.p_status }; Start-Sleep -Milliseconds 250 }; 'none' }
& "$bin/keytool" -genkeypair -alias k -keyalg RSA -storetype PKCS12 -keystore "$dir/key.p12" -storepass changeit -dname CN=localhost -ext san=dns:localhost 2>&1 | Out-Null
'{"mode":"LOCKED","blockedApps":[],"blockedSites":[]}' | Set-Content "$dir\policy.json"; Rule 'BLOCKLIST' @()
$srv = Start-Process $java -ArgumentList "`"$PSScriptRoot/FakeClass.java`"", "`"$dir`"" -PassThru -RedirectStandardOutput "$dir/s1" -RedirectStandardError "$dir/s2"; for ($i = 0; $i -lt 60 -and -not (Select-String ready "$dir/s1" -Quiet); $i++) { Start-Sleep -Milliseconds 250 }
$i = [Diagnostics.ProcessStartInfo]::new($java); $i.WorkingDirectory = $dir; $i.RedirectStandardInput = $true; $i.UseShellExecute = $false
"-Djavax.net.ssl.trustStore=$dir/key.p12", '-Djavax.net.ssl.trustStorePassword=changeit', '-jar', $jar, '--cli' | ForEach-Object { $i.ArgumentList.Add($_) }
$i.Environment['SUPABASE_URL'] = 'https://localhost:8443'; $i.Environment['SUPABASE_PUBLISHABLE_KEY'] = 'sb_publishable_none'; $i.Environment['SUPABASE_KIOSK_EMAIL'] = 'kiosk@localhost'; $i.Environment['SUPABASE_KIOSK_PASSWORD'] = 'none'
$p = [Diagnostics.Process]::Start($i); Start-Sleep 2; $p.StandardInput.WriteLine('join-class 123456 1 Test'); $p.StandardInput.Flush()
$s = Status; Check ($s -eq 'APPLIED') 'joined a class with all apps allowed' $s
Edge; Start-Process notepad.exe; Start-Sleep 8; Check ((Alive msedge) -and (Alive notepad)) 'all allowed: Edge and Notepad stay open'
Rule 'BLOCKLIST' @('msedge.exe'); $t = Closed msedge 16; Check ($null -ne $t) 'teacher blocks Edge: it closes' "$t s"; Check (Alive notepad) 'Notepad stays open'
Edge; Start-Sleep 1; $t = Closed msedge 6; Check ($null -ne $t) 'Edge opened again: closes again' "$t s"
Rule 'BLOCKLIST' @('notepad.exe'); [void](Status); $t = Closed notepad 6; Check ($null -ne $t) 'teacher blocks Notepad and allows Edge: Notepad closes' "$t s"
Edge; Start-Sleep 7; Check (Alive msedge) 'Edge allowed again: stays open'
Rule 'ALLOWLIST' @(); [void](Status); Start-Process notepad.exe; Start-Sleep 1; $a = Closed msedge 6; $b = Closed notepad 6; Check ($null -ne $a -and $null -ne $b) 'listed apps blocked: both close' "$a s, $b s"
Rule $null @(); [void](Status); Edge; Start-Process notepad.exe; Start-Sleep 7; Check ((Alive msedge) -and (Alive notepad)) 'no setting from the server: all allowed'
Check (Alive $n) 'the installed kiosk still runs'
Close-All; $p, $srv | Stop-Process -Force -ErrorAction SilentlyContinue
if ($script:failed) { Write-Host $out; Get-Content "$dir/s2" -Tail 5 -ErrorAction SilentlyContinue }
exit $script:failed
