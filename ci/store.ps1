# Issue 18: Store apps in front. The class service is a stand-in on this machine.
param($jarPath)
$ErrorActionPreference = 'Stop'; $script:failed = 0; $bin = Join-Path $env:JAVA_HOME 'bin'; $java = Join-Path $bin 'java.exe'; $jar = (Resolve-Path $jarPath).Path
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "`n$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
$dir = Join-Path $env:RUNNER_TEMP 'cls'; New-Item -ItemType Directory -Force $dir | Out-Null
& "$bin\javac.exe" -cp $jar -d "$dir\front" "$PSScriptRoot\Front.java"
function Front { "$(& $java -cp "$dir\front;$jar" com.labcontrol.engine.Front)" }
Write-Host "INFO | $((Get-CimInstance Win32_OperatingSystem).Caption) | $env:PROCESSOR_ARCHITECTURE | explorer $([bool](Get-Process explorer -ErrorAction SilentlyContinue))"
$calc = Get-AppxPackage Microsoft.WindowsCalculator -ErrorAction SilentlyContinue; Write-Host "INFO | Calculator from the Store: $($calc.Version)"
Start-Process 'ms-settings:about'; Start-Sleep 8; $f = Front; Check ($f -eq 'SystemSettings.exe') 'Settings (a Store-style app) in front is recognised' $f
Get-Process SystemSettings -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 1
Start-Process charmap.exe; Start-Sleep 3; $f = Front; Check ($f -eq 'charmap.exe') 'a normal program in front is still recognised' $f
Get-Process charmap | Stop-Process -Force
if (-not $calc) { Write-Host "INFO | no Calculator here, class test skipped"; exit $script:failed }
'{"active":true,"version":1,"lease_seconds":60,"mode":"BLOCKLIST","blocked":[]}' | Set-Content -NoNewline "$dir\rule.json"
& "$bin\keytool.exe" -genkeypair -alias k -keyalg RSA -storetype PKCS12 -keystore "$dir\key.p12" -storepass changeit -dname CN=localhost -ext san=dns:localhost 2>&1 | Out-Null
$srv = Start-Process $java -ArgumentList "`"$PSScriptRoot\FakeClass.java`"", "`"$dir`"" -PassThru -RedirectStandardOutput "$dir\s1" -RedirectStandardError "$dir\s2"; for ($i = 0; $i -lt 60 -and -not (Select-String ready "$dir\s1" -Quiet); $i++) { Start-Sleep -Milliseconds 250 }
$i = [Diagnostics.ProcessStartInfo]::new($java); $i.WorkingDirectory = $dir; $i.RedirectStandardInput = $true; $i.UseShellExecute = $false
"-Djavax.net.ssl.trustStore=$dir\key.p12", '-Djavax.net.ssl.trustStorePassword=changeit', '-jar', $jar, '--cli' | ForEach-Object { $i.ArgumentList.Add($_) }
$i.Environment['SUPABASE_URL'] = 'https://localhost:8443'; $i.Environment['SUPABASE_PUBLISHABLE_KEY'] = 'sb_publishable_none'; $i.Environment['SUPABASE_KIOSK_EMAIL'] = 'kiosk@localhost'; $i.Environment['SUPABASE_KIOSK_PASSWORD'] = 'none'
$p = [Diagnostics.Process]::Start($i); Start-Sleep 2; $p.StandardInput.WriteLine('join-class 123456 1 Test'); $p.StandardInput.Flush(); Start-Sleep 6
function Sent { "$(Get-Content "$dir\requests.txt" -Raw -ErrorAction SilentlyContinue)" }
$w = [Diagnostics.Stopwatch]::StartNew(); $seen = $null; Start-Process calc.exe
while ($w.Elapsed.TotalSeconds -lt 30) { $f = Front; if ($f -ne $last) { Write-Host "`nFRONT | $([math]::Round($w.Elapsed.TotalSeconds, 1)) s | $f"; $last = $f }; if ($f -eq 'CalculatorApp.exe' -and -not $seen) { $seen = $w.Elapsed.TotalSeconds } }
Start-Process charmap.exe; Start-Sleep 1; $until = $w.Elapsed.TotalSeconds; $real = $until - $seen; Start-Sleep 8
$ev = @((Sent) -split "`n" | Where-Object { $_ -match 'record_kiosk_events' -and $_ -match 'calculatorapp\.exe' }); $ev | ForEach-Object { Write-Host "SENT | $_" }
$opened = @($ev -cmatch '"action":"OPENED"').Count; Check ($opened -eq 1) 'OPENED is logged once for Calculator' "$opened rows"
$sum = ([regex]::Matches(($ev -join "`n"), 'duration[a-z_]*\\?":\\?"?(\d+)') | ForEach-Object { [int]$_.Groups[1].Value } | Measure-Object -Sum).Sum
Check ([math]::Abs($sum - $real) -le 5) 'the logged time matches the real time' "logged $sum s, in front $([math]::Round($real, 1)) s"
$p, $srv | Stop-Process -Force -ErrorAction SilentlyContinue; Get-Process CalculatorApp, charmap -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
exit $script:failed
