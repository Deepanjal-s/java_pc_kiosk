# Issue 9: class rules for the real VS Code. The class service is a stand-in on this machine.
param($jarPath)
$ErrorActionPreference = 'Stop'; $script:failed = 0; $bin = Join-Path $env:JAVA_HOME_17_X64 'bin'; $java = Join-Path $bin 'java'; $jar = (Resolve-Path $jarPath).Path
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
$dir = Join-Path $env:RUNNER_TEMP 'cls'; New-Item -ItemType Directory -Force $dir | Out-Null; $app = Join-Path $env:RUNNER_TEMP 'vscode'
if ($IsWindows) { curl.exe -sSfL -o "$dir\v.zip" 'https://update.code.visualstudio.com/latest/win32-x64-archive/stable'; Expand-Archive "$dir\v.zip" $app; $code = "$app\Code.exe" }
else { curl -sSfL -o "$dir/v.tgz" 'https://update.code.visualstudio.com/latest/linux-x64/stable'; New-Item -ItemType Directory $app | Out-Null; tar -xzf "$dir/v.tgz" -C $app --strip-components=1; $code = "$app/code" }
function Codes { @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $code }) }
function Open-Code { $o = @('--user-data-dir', "$dir/user", '--extensions-dir', "$dir/ext", '--skip-welcome', '--disable-workspace-trust'); if (-not $IsWindows) { $o += '--no-sandbox', '--disable-gpu' }; Start-Process $code -ArgumentList $o -RedirectStandardOutput "$dir/c1" -RedirectStandardError "$dir/c2"; for ($i = 0; $i -lt 60 -and (Codes).Count -lt 3; $i++) { Start-Sleep -Milliseconds 250 } }
function Closed($s) { $w = [Diagnostics.Stopwatch]::StartNew(); while ($w.Elapsed.TotalSeconds -lt $s) { if (-not (Codes)) { return [math]::Round($w.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 200 }; $null }
$script:v = 0
function Rule($mode, $names) { $script:v++; $rule = @{ active = $true; version = $script:v; lease_seconds = 60; mode = $mode; blocked = @($names) }; ConvertTo-Json -Compress $rule | Set-Content -NoNewline "$dir/rule.json" }
function Status { for ($i = 0; $i -lt 100; $i++) { $m = [regex]::Matches("$(Get-Content "$dir/requests.txt" -Raw -ErrorAction SilentlyContinue)", 'kiosk_heartbeat (\{.*\})') | ForEach-Object { $_.Groups[1].Value | ConvertFrom-Json } | Where-Object p_applied -eq $v | Select-Object -Last 1; if ($m) { return $m.p_status }; Start-Sleep -Milliseconds 250 }; 'none' }
& "$bin/keytool" -genkeypair -alias k -keyalg RSA -storetype PKCS12 -keystore "$dir/key.p12" -storepass changeit -dname CN=localhost -ext san=dns:localhost 2>&1 | Out-Null
Rule 'BLOCKLIST' @()
$srv = Start-Process $java -ArgumentList "`"$PSScriptRoot/FakeClass.java`"", "`"$dir`"" -PassThru -RedirectStandardOutput "$dir/s1" -RedirectStandardError "$dir/s2"; for ($i = 0; $i -lt 60 -and -not (Select-String ready "$dir/s1" -Quiet); $i++) { Start-Sleep -Milliseconds 250 }
$i = [Diagnostics.ProcessStartInfo]::new($java); $i.WorkingDirectory = $dir; $i.RedirectStandardInput = $true; $i.UseShellExecute = $false
"-Djavax.net.ssl.trustStore=$dir/key.p12", '-Djavax.net.ssl.trustStorePassword=changeit', '-jar', $jar, '--cli' | ForEach-Object { $i.ArgumentList.Add($_) }
$i.Environment['SUPABASE_URL'] = 'https://localhost:8443'; $i.Environment['SUPABASE_PUBLISHABLE_KEY'] = 'sb_publishable_none'; $i.Environment['SUPABASE_KIOSK_EMAIL'] = 'kiosk@localhost'; $i.Environment['SUPABASE_KIOSK_PASSWORD'] = 'none'
$p = [Diagnostics.Process]::Start($i); Start-Sleep 2; $p.StandardInput.WriteLine('join-class 123456 1 Test'); $p.StandardInput.Flush()
Check ((Status) -eq 'APPLIED') 'joined, no rules'
Open-Code; Start-Sleep 5; Check ((Codes).Count -ge 3) 'VS Code runs' "$((Codes).Count) processes"
Rule 'BLOCKLIST' @('code.exe'); $t = Closed 16; Check ($null -ne $t) 'blocked: VS Code closes' "$t s"; $s = Status; Check ($s -eq 'APPLIED') 'blocked: the teacher sees APPLIED' $s
Codes | Stop-Process -Force -ErrorAction SilentlyContinue
Open-Code; Start-Sleep 1; $t = Closed 6; Check ($null -ne $t) 'opened again: closes again' "$t s"
Start-Sleep 2; Check ((Get-Content "$dir/requests.txt" -Raw) -match 'code\.exe[^\n]*BLOCKED|BLOCKED[^\n]*code\.exe') 'the block is written down'
Codes | Stop-Process -Force -ErrorAction SilentlyContinue
Rule 'BLOCKLIST' @(); [void](Status); Open-Code; Start-Sleep 6; Check ((Codes).Count -ge 3) 'rule taken back: VS Code stays open'
Rule 'ALLOWLIST' @(); $t = Closed 16; Check ($null -ne $t) 'allow list without VS Code: closes' "$t s"; $s = Status; Check ($s -eq 'APPLIED') 'allow list: status APPLIED' $s
Codes | Stop-Process -Force -ErrorAction SilentlyContinue
Rule 'ALLOWLIST' @('code.exe'); [void](Status); Open-Code; Start-Sleep 6; Check ((Codes).Count -ge 3) 'allow list with VS Code: stays open'
Codes | Stop-Process -Force -ErrorAction SilentlyContinue; $p, $srv | Stop-Process -Force -ErrorAction SilentlyContinue
if ($script:failed) { Get-Content "$dir/s2", "$dir/c2" -Tail 5 -ErrorAction SilentlyContinue }
exit $script:failed
