# A whole class on the Windows kit with a made-up school: real pages in a real browser, through the service, in both modes.
param($zip, $extension, $browser)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; $script:failed = 0; $data = "$env:ProgramData\LabControlStudentAgent"; $exe = 'LabControlStudentAgent'
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; $d = "$detail" -replace '\s+', ' '; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $browser`: $what | $($d.Substring(0, [Math]::Min(500, $d.Length)))" }
function Until($seconds, $test) { $end = (Get-Date).AddSeconds($seconds); while ((Get-Date) -lt $end) { if (& $test) { return $true }; Start-Sleep -Milliseconds 500 }; $false }
Stop-Service W3SVC -Force -ErrorAction SilentlyContinue   # it may sit on port 80
Add-Content "$env:WINDIR\System32\drivers\etc\hosts" "`n127.0.0.1 vlgrrsmjezjnoimmwash.supabase.co plants.test other.test blocked.test"
$kit = 'C:\stick'; New-Item -ItemType Directory -Force "$kit\program", "$kit\settings", "$kit\scripts" | Out-Null
Expand-Archive (Resolve-Path $zip) 'C:\unz'; Copy-Item "C:\unz\$exe" "$kit\program" -Recurse; Copy-Item $extension "$kit\edge-extension" -Recurse; Copy-Item "$PSScriptRoot\kit\*.ps1" "$kit\scripts"
Get-ChildItem "$kit\program", "$kit\edge-extension" -Recurse -File | ForEach-Object { "$((Get-FileHash -LiteralPath $_.FullName).Hash.ToLower())  $($_.FullName.Substring($kit.Length + 1))" } | Set-Content "$kit\scripts\checksums.txt"
"SUPABASE_URL=https://vlgrrsmjezjnoimmwash.supabase.co`nSUPABASE_PUBLISHABLE_KEY=sb_publishable_madeup" | Set-Content "$kit\settings\school.properties"
$dir = Join-Path $env:RUNNER_TEMP 'school'; New-Item -ItemType Directory -Force $dir | Out-Null; $bin = Join-Path $env:JAVA_HOME_17_X64 'bin'
& "$bin\keytool" -genkeypair -alias k -keyalg RSA -storetype PKCS12 -keystore "$dir\key.p12" -storepass changeit -dname CN=vlgrrsmjezjnoimmwash.supabase.co -ext san=dns:vlgrrsmjezjnoimmwash.supabase.co 2>&1 | Out-Null
$trust = "-Djavax.net.ssl.trustStore=$dir\key.p12 -Djavax.net.ssl.trustStorePassword=changeit"
$school = Start-Process "$bin\java.exe" -ArgumentList "`"$PSScriptRoot\ubuntu\Classroom.java`"", "`"$dir`"" -PassThru -RedirectStandardOutput "$dir\s1" -RedirectStandardError "$dir\s2"
Check (Until 30 { Select-String ready "$dir\s1" -Quiet }) 'the made-up school runs' (Get-Content "$dir\s2" -Raw)
function Setup([string[]]$more) {
    $env:JAVA_TOOL_OPTIONS = $trust; $n = @('-Number', '4') + $more; if ($browser -eq 'Chrome') { $n += '-Hide', 'Edge' }
    $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\setup.ps1" -NoQuestions @n 2>&1 | Out-String; $code = $LASTEXITCODE; $env:JAVA_TOOL_OPTIONS = ''
    New-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Services\LabControlKiosk Environment -PropertyType MultiString -Value ([string[]]"JAVA_TOOL_OPTIONS=$trust") -Force | Out-Null
    Kiosk | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }   # the service starts Java again 3 seconds later, but with its old variables
    Restart-Service LabControlKiosk -ErrorAction SilentlyContinue; Start-Service LabControlKiosk -ErrorAction SilentlyContinue
    [pscustomobject]@{ code = $code; text = $o }
}
function Kiosk { @(Get-Process $exe -ErrorAction SilentlyContinue) }
function Records { @(Get-Content "$dir\events.txt" -ErrorAction SilentlyContinue | ForEach-Object { ($_ | ConvertFrom-Json).p_events } | ForEach-Object { $_.fields | Add-Member kind $_.kind -PassThru -Force }) }
function Page($url, $who) { @(Records | Where-Object { $_.kind -eq 'usage' -and $_.page_url -eq $url -and $_.student_id -eq $who -and $_.class_code -eq 'c1' }).Count }
function Order($what, $url = '') { try { $c = (Invoke-WebRequest "http://127.0.0.1:9333/$what`?u=$([uri]::EscapeDataString($url))" -UseBasicParsing -TimeoutSec 40).Content; if ($c -is [byte[]]) { [Text.Encoding]::UTF8.GetString($c) } else { "$c" } } catch { '' } }
function Visit($url) { Order go $url | Out-Null; Start-Sleep 3 }
function Ask($path, $body) { $h = @{ Authorization = "Bearer $((Get-Content "$data\pairing-code.txt" -Raw).Trim())" }; try { if ($body) { Invoke-RestMethod "http://127.0.0.1:48731/kiosk/$path" -Method Post -Headers $h -Body $body -TimeoutSec 60 } else { Invoke-RestMethod "http://127.0.0.1:48731/kiosk/$path" -Headers $h -TimeoutSec 10 } } catch { $null } }
function Waiting($text) { @(Get-ChildItem "$data\private\pending" -Recurse -Filter *.json -ErrorAction SilentlyContinue | Where-Object { Select-String -LiteralPath $_.FullName -SimpleMatch $text -Quiet }).Count }
# A paused server is a server that does not answer: the same as no internet.
Add-Type -Namespace T -Name N -MemberDefinition '[DllImport("ntdll.dll")] public static extern int NtSuspendProcess(IntPtr p); [DllImport("ntdll.dll")] public static extern int NtResumeProcess(IntPtr p);'

Write-Host '--- silent'
New-Item "$dir\class-not-started" | Out-Null
# On a PC with Edge the teacher keeps msedge.exe allowed, as the guide says. Chrome is protected by the setup.
if ($browser -eq 'Edge') { New-Item "$dir\edge-allowed" | Out-Null }
$r = Setup '-Mode', 'silent', '-ClassCode', '1a2b-3c4d'; Check ($r.code -eq 0 -and $r.text -match 'Mode: silent') 'the setup in silent mode' $r.text
$env:KIOSK_EXTENSION = 'C:\WorkshopKiosk\edge-extension'; $env:KIOSK_CODE = "$data\pairing-code.txt"; $env:KIOSK_BROWSER = if ($browser -eq 'Edge') { "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe" } else { "$env:ProgramFiles\Google\Chrome\Application\chrome.exe" }
$web = Start-Process node -ArgumentList '-e', '"require(''http'').createServer((q,s)=>{s.setHeader(''content-type'',''text/html'');s.end(''<title>Offline page</title>ok'')}).listen(8098,''127.0.0.1'')"' -PassThru
$node = Start-Process node -ArgumentList "`"$PSScriptRoot\ubuntu\browser.cjs`"", 'C:\profile' -PassThru -RedirectStandardOutput "$dir\b1" -RedirectStandardError "$dir\b2"
Check (Until 60 { Order version }) 'the browser of the PC opens and stays open' "$(Order version) $(Get-Content "$dir\b1" -Raw)"
Check ((Order paired) -match 'The kiosk accepts it') 'the pairing code works on the options page' (Order paired)
Check (Until 60 { @(Get-Process KioskSession -ErrorAction SilentlyContinue).Count -gt 0 }) 'the part in the session runs'
Visit 'http://plants.test/too-early'; Start-Sleep 50; Check ((Page 'http://plants.test/too-early' 'PC 4') -eq 0 -and (Waiting 'too-early') -eq 0) 'before the teacher starts the class nothing is recorded'
Remove-Item "$dir\class-not-started"; Check (Until 130 { (Ask policy).session }) 'the teacher starts the class: the PC joins within 130 seconds'; Start-Sleep 32
Visit 'http://plants.test/leaf?part=2'; Visit 'http://plants.test/x?a=1&token=S3cretValue99'; Visit 'http://blocked.test/video'; Visit 'http://plants.test/last'
Check (Until 75 { Page 'http://plants.test/leaf?part=2' 'PC 4' }) 'a page arrives with its full address, under the class and the PC number' (Records | Select-Object -Last 2 | ConvertTo-Json -Compress)
Check (@(Records | Where-Object { $_.page_url -eq 'http://plants.test/leaf?part=2' -and $_.page_title -match 'Page /leaf' }).Count -eq 1) 'once, and with its title'
Check ((Until 50 { Page 'http://plants.test/x?a=1&token=removed' 'PC 4' }) -and -not (Select-String 'S3cretValue99' "$dir\events.txt" -Quiet)) 'a token in the address is removed'
Check ((Until 50 { @(Records | Where-Object { $_.action -eq 'BLOCKED' -and $_.app_name -eq 'blocked.test' }).Count }) -and -not (Select-String '^blocked.test/video' "$dir\web.txt" -Quiet)) 'a blocked site does not open and is reported'
Start-Sleep 20; $notepad = Start-Process notepad -PassThru; Start-Sleep 6; $image = if ($browser -eq 'Edge') { 'msedge.exe' } else { 'chrome.exe' }
Check (Until 75 { @(Records | Where-Object { $_.kind -eq 'usage' -and $_.process_name -eq $image -and [int]"0$($_.usage_duration_seconds)" -gt 10 }).Count }) 'the time in the browser is measured, although the service cannot see windows' (Records | Where-Object { $_.process_name -eq $image } | Select-Object -Last 2 | ConvertTo-Json -Compress)
Stop-Process -Id $notepad.Id -Force -ErrorAction SilentlyContinue; Get-Process Notepad -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Write-Host '--- calls'
Until 60 { (Waiting 'page_url') -eq 0 } | Out-Null; $from = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); foreach ($i in 1..4) { Visit "http://plants.test/minute$i"; Start-Sleep ([Math]::Max(0, $from + $i * 60 - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds())) }
$calls = @(Get-Content "$dir\calls.txt" | Where-Object { [long]($_ -split ' ')[0] -ge $from } | ForEach-Object { ($_ -split ' ')[1] }); Check ($calls.Count -le 9) 'a page a minute for 4 minutes: at most 9 calls, as in PR 43' "$($calls.Count): $(($calls | Group-Object | ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', ')"
Write-Host '--- no internet'
[T.N]::NtSuspendProcess($school.Handle) | Out-Null
foreach ($i in 1, 2) { Visit "http://other.test:8098/offline$i" }; Start-Sleep 50; Check ((Waiting 'offline') -eq 2) 'without internet the pages wait on the disk' (Waiting 'offline')
$before = @(Get-Process KioskService).Id; Stop-Process -Name KioskService -Force; Check ((Until 60 { $now = @(Get-Process KioskService -ErrorAction SilentlyContinue).Id; $now -and "$now" -ne "$before" -and (Kiosk).Count }) -and (Waiting 'offline') -eq 2) 'an administrator kills the service: it comes back and the pages still wait' (Waiting 'offline')
[T.N]::NtResumeProcess($school.Handle) | Out-Null
Check (Until 120 { (Page 'http://other.test:8098/offline1' 'PC 4') -and (Page 'http://other.test:8098/offline2' 'PC 4') }) 'with internet again they are sent'
Check (Until 130 { (Ask policy).session }) 'the service joins the class again by itself'

Write-Host '--- visible'
$r = Setup '-Mode', 'visible'; Check ($r.code -eq 0 -and $r.text -match 'Mode: students sign in') 'the same PC, set up again for students' $r.text
Check (Until 75 { @(Get-Process KioskSession -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -match 'PC 4' }).Count }) 'the sign-in window is there'
$wrong = Ask sign-in '{"way":"CLASS_PIN","admission":"S-1","phone":"9876543210","pin":"111111"}'; Check ($wrong.error -match "Those details didn't work" -and -not $wrong.student) 'a wrong class PIN is refused' $wrong.error
$right = Ask sign-in '{"way":"CLASS_PIN","admission":"S-1","phone":"9876543210","pin":"246810"}'; Check ($right.student -eq 'Asha Test') 'class PIN, admission number and phone: in the class with the right name' ($right | ConvertTo-Json -Compress)
Start-Sleep 34; Visit 'http://plants.test/with-name'; Check (Until 75 { Page 'http://plants.test/with-name' 'S-1' }) 'pages are recorded under the admission number'
Stop-Process -Name KioskSession -Force; Visit 'http://plants.test/without-window'; Check (Until 75 { Page 'http://plants.test/without-window' 'S-1' }) 'pages are recorded also after the window was ended'
Check ((Until 60 { @(Get-Process KioskSession -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -match 'PC 4' }).Count }) -and (Ask session '{}').student -eq 'Asha Test') 'the window comes back and the student is still signed in'
New-Item "$dir\class-over" | Out-Null; Check (Until 200 { (Ask session '{}').status -eq 'No active class' }) 'the end of the class reaches the PC'
Stop-Process -Id $node.Id, $web.Id -Force -ErrorAction SilentlyContinue
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\remove.ps1" -NoQuestions 2>&1 | Out-String; Check ($LASTEXITCODE -eq 0 -and -not (Test-Path C:\WorkshopKiosk) -and -not (Test-Path $data) -and -not (Get-Service LabControlKiosk -ErrorAction SilentlyContinue)) 'the removal takes everything away' $o
if ($script:failed) { Write-Host '--- calls and events'; Get-Content "$dir\calls.txt" -Tail 20; Get-Content "$dir\events.txt" -Tail 3; Get-Content "$dir\b1", "$dir\b2" -Tail 10; Get-Content "$data\private\service.log" -Tail 30 -ErrorAction SilentlyContinue }
Stop-Process -Id $school.Id -Force -ErrorAction SilentlyContinue; exit $script:failed
