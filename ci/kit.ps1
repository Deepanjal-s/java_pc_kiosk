# Tests the workshop kit's setup with made-up settings. No login; the class service is not reachable from here.
param($zip, $extension)
$ErrorActionPreference = 'Stop'; $script:failed = 0; $data = "$env:ProgramData\LabControlStudentAgent"; $exe = 'LabControlStudentAgent'
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
$ProgressPreference = 'SilentlyContinue'; Add-Content "$env:WINDIR\System32\drivers\etc\hosts" "`n127.0.0.1 vlgrrsmjezjnoimmwash.supabase.co"
$kit = 'E:\'; if (-not (Test-Path $kit)) { $kit = 'C:\' }; $kit += 'USB stick\kit'; New-Item -ItemType Directory -Force "$kit\program", "$kit\settings", "$kit\scripts" | Out-Null
Expand-Archive (Resolve-Path $zip) 'C:\unz'; Copy-Item "C:\unz\$exe" "$kit\program" -Recurse; Copy-Item $extension "$kit\edge-extension" -Recurse; Copy-Item "$PSScriptRoot\kit\*.ps1" "$kit\scripts"
Get-ChildItem "$kit\program", "$kit\edge-extension" -Recurse -File | ForEach-Object { "$((Get-FileHash -LiteralPath $_.FullName).Hash.ToLower())  $($_.FullName.Substring($kit.Length + 1))" } | Set-Content "$kit\scripts\checksums.txt"
function Setup($number) { $n = if ($number) { "-Number", $number } else { @() }; $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\setup.ps1" -NoQuestions @n 2>&1 | Out-String; [pscustomobject]@{ code = $LASTEXITCODE; text = $o } }
function Settings($url, $key, $more = '') { "# one file for all PCs`nSUPABASE_URL=$url`nSUPABASE_PUBLISHABLE_KEY=$key`n$more" | Set-Content "$kit\settings\school.properties" }
function Pcs { , @(Get-Content "$dir\pcs.txt" -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch 'another computer' }) }
$dev = 'https://vlgrrsmjezjnoimmwash.supabase.co'; $madeup = 'sb_publishable_madeup'
Settings 'https://someoneelse.supabase.co' $madeup; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'is not PVN Hostel' -and -not (Test-Path C:\WorkshopKiosk)) 'another project is refused'
Settings $dev 'PLACEHOLDER-KEY'; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'not finished') 'unfinished settings are refused'
Settings $dev 'sb_secret_madeup'; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'not finished') 'a secret key is refused'
Settings $dev $madeup 'SUPABASE_KIOSK_PASSWORD=x'; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'Remove the other lines') 'a kit with a login is refused'
Settings $dev $madeup; $r = Setup ''; Check ($r.code -eq 1 -and $r.text -match 'Type the number') 'no number is refused'
Add-Content "$kit\edge-extension\options.js" ' '; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'damaged') 'damaged stick is noticed'; Copy-Item "$extension\options.js" "$kit\edge-extension\options.js" -Force
$r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'No connection to the server') 'without the server: clear message, and the PC id could be read' $r.text.Trim()

# The stand-in for the school's server. The kiosk trusts it only through this test's certificate.
$dir = Join-Path $env:RUNNER_TEMP 'school'; New-Item -ItemType Directory -Force $dir | Out-Null; $bin = Join-Path $env:JAVA_HOME_17_X64 'bin'
& "$bin\keytool" -genkeypair -alias k -keyalg RSA -storetype PKCS12 -keystore "$dir\key.p12" -storepass changeit -dname CN=vlgrrsmjezjnoimmwash.supabase.co -ext san=dns:vlgrrsmjezjnoimmwash.supabase.co 2>&1 | Out-Null
[Environment]::SetEnvironmentVariable('JAVA_TOOL_OPTIONS', "-Djavax.net.ssl.trustStore=$dir\key.p12 -Djavax.net.ssl.trustStorePassword=changeit", 'Machine'); $env:JAVA_TOOL_OPTIONS = "-Djavax.net.ssl.trustStore=$dir\key.p12 -Djavax.net.ssl.trustStorePassword=changeit"
$srv = Start-Process "$bin\java.exe" -ArgumentList "`"$PSScriptRoot\FakeSchool.java`"", "`"$dir`"" -PassThru -RedirectStandardOutput "$dir\s1" -RedirectStandardError "$dir\s2"; for ($i = 0; $i -lt 80 -and -not (Select-String ready "$dir\s1" -Quiet); $i++) { Start-Sleep -Milliseconds 250 }
$r = Setup '7'; Check ($r.code -eq 1 -and $r.text -match 'already registered from another computer' -and -not (Test-Path "$data\pc.properties")) 'a number of another computer is refused'
$r = Setup '2'; Check ($r.code -eq 0 -and $r.text -match 'DONE. Registered. This is PC 2') 'setup works with only a number' $(if ($r.code) { $r.text }); $first = Pcs
$code = Get-Content "$data\pairing-code.txt" -Raw; $key = @(Get-Content "$data\pc.properties" | Where-Object { $_ -match '^PC_KEY=' })[0].Substring(7)
Check ($code -match '^[A-Za-z0-9_-]{43}$' -and $key -match '^[0-9a-f]{64}$') 'pairing code and own key are made'; Check (-not $r.text.Contains($key) -and -not $r.text.Contains($code)) 'neither is on the screen'
$r = Setup ''; Check ($r.code -eq 0 -and $r.text -match 'This is PC 2' -and (Get-Content "$data\pairing-code.txt" -Raw) -eq $code) 'second setup keeps the number and the pairing code'
Check ((Pcs).Count -eq 1 -and (Pcs)[0].Split(' ')[1] -eq $first[0].Split(' ')[1]) 'still one PC, with the same id'
$desk = [Environment]::GetFolderPath('CommonDesktopDirectory'); Check ((Test-Path "$desk\Workshop kiosk.lnk") -and (Test-Path "$desk\Copy pairing code.lnk")) 'both shortcuts are on the desktop'

# A student account without administrator rights.
$pw = 'Aa1!' + [guid]::NewGuid().ToString('N').Substring(0, 12); $sec = ConvertTo-SecureString $pw -AsPlainText -Force; New-LocalUser student -Password $sec | Out-Null; Add-LocalGroupMember -SID S-1-5-32-545 -Member student
$cred = [pscredential]::new("$env:COMPUTERNAME\student", $sec); $share = 'C:\share'; New-Item -ItemType Directory $share | Out-Null; & icacls $share /grant '*S-1-5-32-545:(OI)(CI)F' | Out-Null
@'
$r = @{}; $d = "$env:ProgramData\LabControlStudentAgent"
foreach ($f in "$d\supabase.local.properties", "$d\pc.properties", "$d\pairing-code.txt", 'C:\WorkshopKiosk\start.cmd') { try { [IO.File]::AppendAllText($f, 'x'); $r["changed $f"] = $true } catch {} }
$r.reads = [bool](Get-Content "$d\supabase.local.properties"); $r | ConvertTo-Json | Set-Content C:\share\student.json
'@ | Set-Content "$share\s.ps1"
Start-Process powershell.exe -Credential $cred -WorkingDirectory $share -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File C:\share\s.ps1' -Wait; $s = Get-Content "$share\student.json" -Raw; Check ($s -match '"reads":\s*true' -and $s -notmatch 'changed') 'a student can use but not change the files' ($s -replace '\s+', ' ')
$shell = New-Object -ComObject WScript.Shell
Start-Process $shell.CreateShortcut("$desk\Workshop kiosk.lnk").TargetPath
$h = $null; for ($i = 0; $i -lt 60; $i++) { try { $h = Invoke-WebRequest 'http://127.0.0.1:48731/kiosk/policy' -Headers @{ Authorization = "Bearer $code" } -UseBasicParsing; break } catch { Start-Sleep -Milliseconds 500 } }
Check ($h.StatusCode -eq 200) 'the shortcut starts the kiosk and the extension can reach it' "$($h.Content)"
$bad = 0; try { Invoke-WebRequest 'http://127.0.0.1:48731/kiosk/policy' -Headers @{ Authorization = 'Bearer wrong' } -UseBasicParsing | Out-Null } catch { $bad = [int]$_.Exception.Response.StatusCode }; Check ($bad -eq 401) 'a wrong code is refused' $bad
$n = @(Get-Process $exe).Count; Start-Process $shell.CreateShortcut("$desk\Workshop kiosk.lnk").TargetPath; Start-Sleep 6; Check (@(Get-Process $exe).Count -eq $n) 'a second click does not start a second kiosk' "$n"
$ok = $false; for ($i = 0; $i -lt 60 -and -not $ok; $i++) { $ok = (Get-Content "$dir\seen.txt" -ErrorAction SilentlyContinue | Select-Object -Last 1) -eq 'true'; Start-Sleep -Milliseconds 500 }; Check $ok 'the running kiosk tells the server that PC 2 is on'
$r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'kiosk is running') 'setup says so while the kiosk runs'
# The kiosk starts by itself, and closes the listed browsers before anyone joins a class.
function Kiosk($user) { @(Get-CimInstance Win32_Process -Filter "Name='$exe.exe'" | Where-Object { (Invoke-CimMethod -InputObject $_ -MethodName GetOwner).User -eq $user }) }
function Until($seconds, $test) { for ($i = 0; $i -lt $seconds * 2; $i++) { if (& $test) { return $true }; Start-Sleep -Milliseconds 500 }; $false }
$chrome = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"; $edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
function Browser($path, $name, $as = @{}) { $arguments = "--headless=new --no-sandbox --remote-debugging-port=0 --user-data-dir=C:\share\$name about:blank"; Start-Process $path -ArgumentList $arguments -WorkingDirectory $share -PassThru @as }
$t = Get-ScheduledTask -TaskName WorkshopKiosk; Check ($t.Triggers[0].CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger' -and -not $t.Triggers[0].UserId -and $t.Principal.GroupId -match 'Users') 'the kiosk starts at every sign-in of every account' "$($t.Principal.GroupId)"
@'
$r = @{}; foreach ($a in '/change /tn WorkshopKiosk /disable', '/delete /tn WorkshopKiosk /f') { cmd /c "schtasks $a >nul 2>&1"; $r[$a] = $LASTEXITCODE }
try { [IO.File]::AppendAllText("$env:ProgramData\LabControlStudentAgent\always-blocked.txt", 'x'); $r.list = 0 } catch { $r.list = 1 }; $r | ConvertTo-Json | Set-Content C:\share\task.json
'@ | Set-Content "$share\t.ps1"
Start-Process powershell.exe -Credential $cred -WorkingDirectory $share -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File C:\share\t.ps1' -Wait; $s = Get-Content "$share\task.json" -Raw | ConvertFrom-Json
Check (@($s.PSObject.Properties | Where-Object { $_.Value -eq 0 }).Count -eq 0 -and (Get-ScheduledTask -TaskName WorkshopKiosk).State -ne 'Disabled') 'a student cannot switch the start off or change the list' (($s | ConvertTo-Json) -replace '\s+', ' ')
$b = Browser $chrome 'c1'; Check (Until 15 { $b.HasExited }) 'Chrome closes although nobody has joined a class'
$b = Browser $edge 'e1'; Start-Sleep 8; Check (-not $b.HasExited) 'Edge stays open'; Stop-Process -Id $b.Id -Force -ErrorAction SilentlyContinue
# A real sign-in of the student account, twice: the second one stands for the restart.
Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 0; Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' UserAuthentication 0
Start-Service TermService; Add-LocalGroupMember -SID S-1-5-32-555 -Member student
New-Item -Force 'HKCU:\Software\Microsoft\Terminal Server Client' | Out-Null; Set-ItemProperty 'HKCU:\Software\Microsoft\Terminal Server Client' AuthenticationLevelOverride 0 -Type DWord
& cmdkey /generic:TERMSRV/127.0.0.2 "/user:$env:COMPUTERNAME\student" "/pass:$pw" | Out-Null
foreach ($round in 'first sign-in', 'sign-in after a restart') {
    $rdp = Start-Process mstsc.exe -ArgumentList '/v:127.0.0.2 /w:1024 /h:768' -PassThru
    $up = Until 90 { (Kiosk 'student').Count -gt 0 }; Check $up "$round`: the kiosk starts by itself for a student without administrator rights" ((& query user 2>&1 | Out-String) -replace '\s+', ' ')
    if ($up) { Start-Sleep 8; $b = Browser $chrome 'c2' @{ Credential = $cred }; Check (Until 20 { $b.HasExited }) "$round`: Chrome of the student closes" }
    foreach ($k in Kiosk 'student') { & logoff $k.SessionId }; Check (Until 40 { (Kiosk 'student').Count -eq 0 }) "$round`: signed out"
    Stop-Process -Id $rdp.Id -Force -ErrorAction SilentlyContinue; Start-Sleep 3
}
$b = Browser $chrome 'c3' @{ Credential = $cred }; Start-Sleep 8; Check (-not $b.HasExited) 'without the kiosk, Chrome of the student stays open'; Stop-Process -Id $b.Id -Force -ErrorAction SilentlyContinue
Check (@(Get-ChildItem 'C:\Users\student\AppData\Local\LabControlStudentAgent\pending' -Recurse -File -ErrorAction SilentlyContinue).Count -eq 0) 'closing without a class makes no records to send'
Start-Process $shell.CreateShortcut("$desk\Copy pairing code.lnk").TargetPath; Start-Sleep 3; Check ("$(Get-Clipboard)".Trim() -eq $code) 'the second shortcut copies the pairing code'
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\remove.ps1" 2>&1 | Out-String; Check ($LASTEXITCODE -eq 0 -and -not (Test-Path C:\WorkshopKiosk) -and -not (Test-Path $data) -and -not (Get-ScheduledTask -TaskName WorkshopKiosk -ErrorAction SilentlyContinue) -and -not (Test-Path "$desk\Workshop kiosk.lnk") -and -not (Get-Process $exe -ErrorAction SilentlyContinue)) 'remove takes everything away' $o.Trim()
$b = Browser $chrome 'c4'; Start-Sleep 8; Check (-not $b.HasExited) 'after the removal, Chrome stays open'; Stop-Process -Id $b.Id -Force -ErrorAction SilentlyContinue
$r = Setup '2'; Check ($r.code -eq 0 -and (Pcs).Count -eq 1 -and (Pcs)[0].Split(' ')[1] -eq $first[0].Split(' ')[1] -and (Pcs)[0].Split(' ')[2] -ne $first[0].Split(' ')[2]) 'removed and installed again: the same PC 2, with a new key'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\remove.ps1" 2>&1 | Out-Null
New-Item -ItemType Directory $data | Out-Null; 'x' | Set-Content "$data\supabase.local.properties"; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'not from this kit') 'settings of another kiosk are not overwritten'
exit $script:failed
