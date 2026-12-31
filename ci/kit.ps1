# Tests the workshop kit's setup with made-up settings. No login; the class service is not reachable from here.
param($zip, $extension)
$ErrorActionPreference = 'Stop'; $script:failed = 0; $data = "$env:ProgramData\LabControlStudentAgent"; $exe = 'LabControlStudentAgent'
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
$ProgressPreference = 'SilentlyContinue'; Add-Content "$env:WINDIR\System32\drivers\etc\hosts" "`n127.0.0.1 vlgrrsmjezjnoimmwash.supabase.co"
$kit = 'E:\'; if (-not (Test-Path $kit)) { $kit = 'C:\' }; $kit += 'USB stick\kit'; New-Item -ItemType Directory -Force "$kit\program", "$kit\settings", "$kit\scripts" | Out-Null
Expand-Archive (Resolve-Path $zip) 'C:\unz'; Copy-Item "C:\unz\$exe" "$kit\program" -Recurse; Copy-Item $extension "$kit\edge-extension" -Recurse; Copy-Item "$PSScriptRoot\kit\*.ps1" "$kit\scripts"
Get-ChildItem "$kit\program", "$kit\edge-extension" -Recurse -File | ForEach-Object { "$((Get-FileHash -LiteralPath $_.FullName).Hash.ToLower())  $($_.FullName.Substring($kit.Length + 1))" } | Set-Content "$kit\scripts\checksums.txt"
function Setup($number, $hide) { $n = @(if ($number) { "-Number", $number }); if ($hide) { $n += '-Hide', $hide }; $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\setup.ps1" -NoQuestions @n 2>&1 | Out-String; [pscustomobject]@{ code = $LASTEXITCODE; text = $o } }
function Settings($url, $key, $more = '') { "# one file for all PCs`nSUPABASE_URL=$url`nSUPABASE_PUBLISHABLE_KEY=$key`n$more" | Set-Content "$kit\settings\school.properties" }
function Pcs { , @(Get-Content "$dir\pcs.txt" -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch 'another computer' }) }
$dev = 'https://vlgrrsmjezjnoimmwash.supabase.co'; $madeup = 'sb_publishable_madeup'
$policies = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; if (-not (Test-Path $policies)) { New-Item $policies -Force | Out-Null }; Set-ItemProperty $policies InPrivateModeAvailability 2 -Type DWord
function Edges { $p = Get-ItemProperty $policies; "$($p.InPrivateModeAvailability)/$($p.BrowserGuestModeEnabled)/$($p.BrowserAddProfileEnabled)" }
$edgeBefore = Edges
Settings 'https://someoneelse.supabase.co' $madeup; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'is not PVN Hostel' -and -not (Test-Path C:\WorkshopKiosk)) 'another project is refused'
Settings $dev 'PLACEHOLDER-KEY'; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'not finished') 'unfinished settings are refused'
Settings $dev 'sb_secret_madeup'; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'not finished') 'a secret key is refused'
Settings $dev $madeup 'SUPABASE_KIOSK_PASSWORD=x'; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'Remove the other lines') 'a kit with a login is refused'
Settings $dev $madeup; $r = Setup ''; Check ($r.code -eq 1 -and $r.text -match 'Type the number') 'no number is refused'
Add-Content "$kit\edge-extension\options.js" ' '; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'damaged') 'damaged stick is noticed'; Copy-Item "$extension\options.js" "$kit\edge-extension\options.js" -Force
# A made-up service with the name of a restore program. It is never started.
& sc.exe create DFServ binPath= C:\madeup.exe DisplayName= "Deep Freeze (made up)" | Out-Null
$r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'Switch the restore program off first' -and -not (Test-Path C:\WorkshopKiosk) -and -not (Test-Path $data)) 'a restore program stops the setup before anything is copied'
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\setup.ps1" -NoQuestions -Thawed -Number 2 2>&1 | Out-String; Check ($o -match 'No connection to the server') 'if it is thawed, the setup goes on'
& sc.exe delete DFServ | Out-Null
$labPassword = ConvertTo-SecureString ('Aa1!' + [guid]::NewGuid().ToString('N').Substring(0, 12)) -AsPlainText -Force; New-LocalUser labadmin -Password $labPassword | Out-Null; Add-LocalGroupMember -SID S-1-5-32-544 -Member labadmin
foreach ($f in "$kit\program\$exe\$exe.exe", "$kit\edge-extension\manifest.json", "$kit\scripts\setup.ps1") { Set-Content -LiteralPath $f -Stream Zone.Identifier "[ZoneTransfer]`r`nZoneId=3" }
$r = Setup '2'; $names = [regex]::Match($r.text, 'administrators: ([^.]*)').Groups[1].Value; Check ($names -match 'labadmin' -and $names -notmatch $env:USERNAME) 'setup names another administrator' $names; Remove-LocalUser labadmin
Check ($r.code -eq 1 -and $r.text -match 'No connection to the server') 'without the server: clear message, and the PC id could be read' $r.text.Trim()

# The stand-in for the school's server. The kiosk trusts it only through this test's certificate.
$dir = Join-Path $env:RUNNER_TEMP 'school'; New-Item -ItemType Directory -Force $dir | Out-Null; $bin = Join-Path $env:JAVA_HOME_17_X64 'bin'
& "$bin\keytool" -genkeypair -alias k -keyalg RSA -storetype PKCS12 -keystore "$dir\key.p12" -storepass changeit -dname CN=vlgrrsmjezjnoimmwash.supabase.co -ext san=dns:vlgrrsmjezjnoimmwash.supabase.co 2>&1 | Out-Null
[Environment]::SetEnvironmentVariable('JAVA_TOOL_OPTIONS', "-Djavax.net.ssl.trustStore=$dir\key.p12 -Djavax.net.ssl.trustStorePassword=changeit", 'Machine'); $env:JAVA_TOOL_OPTIONS = "-Djavax.net.ssl.trustStore=$dir\key.p12 -Djavax.net.ssl.trustStorePassword=changeit"
$srv = Start-Process "$bin\java.exe" -ArgumentList "`"$PSScriptRoot\FakeSchool.java`"", "`"$dir`"" -PassThru -RedirectStandardOutput "$dir\s1" -RedirectStandardError "$dir\s2"; for ($i = 0; $i -lt 80 -and -not (Select-String ready "$dir\s1" -Quiet); $i++) { Start-Sleep -Milliseconds 250 }
$r = Setup '7'; Check ($r.code -eq 1 -and $r.text -match 'already registered from another computer' -and -not (Test-Path "$data\pc.properties")) 'a number of another computer is refused'
$r = Setup '2'; Check ($r.code -eq 0 -and $r.text -match 'DONE. Registered. This is PC 2') 'setup works with only a number' $(if ($r.code) { $r.text }); $first = Pcs
Check (-not (Get-ChildItem C:\WorkshopKiosk -Recurse -File | Where-Object { Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue })) 'a kit from a download works, the copy has no mark'
Check ((Edges) -eq '1/0/0' -and $edgeBefore -eq '2//') 'Edge opens no InPrivate, guest or new profile windows' "$edgeBefore then $(Edges)"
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
$old = @(Get-Process $exe).Id; $r = Setup '2'; Check ($r.code -eq 0 -and -not (Get-Process -Id $old -ErrorAction SilentlyContinue)) 'setup closes a running kiosk by itself' $(if ($r.code) { $r.text })
if (-not (Get-Process $exe -ErrorAction SilentlyContinue)) { Start-Process $shell.CreateShortcut("$desk\Workshop kiosk.lnk").TargetPath; Start-Sleep 8 }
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
function Watchdog { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*WorkshopKiosk\watch.ps1*' }) }
function Policy($user) { $sid = (Get-LocalUser $user).SID.Value; (Get-ItemProperty "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Policies\System" -ErrorAction SilentlyContinue).DisableTaskMgr }
function Log { "$(Get-Content C:\WorkshopKiosk\watch.log -ErrorAction SilentlyContinue)" }
function Ended($who, $as) {   # ends the kiosk the way that person can, and measures how long it stays away
    $before = @((Kiosk $who).ProcessId); Start-Process cmd.exe -ArgumentList "/c taskkill /F /IM $exe.exe /FI `"USERNAME eq $who`"" -WorkingDirectory $share -Wait @as
    $gone = Until 5 { -not (Get-Process -Id $before -ErrorAction SilentlyContinue) }; $clock = [Diagnostics.Stopwatch]::StartNew()
    $back = Until 60 { (Kiosk $who).Count -gt 0 }; [pscustomobject]@{ ok = $gone -and $back; text = "gone=$gone back=$back after $([int]$clock.Elapsed.TotalSeconds) s $(Log)" }
}
@'
$r = @{}; foreach ($a in '/end /tn WorkshopKioskWatch', '/change /tn WorkshopKioskWatch /disable', '/delete /tn WorkshopKioskWatch /f') { cmd /c "schtasks $a >nul 2>&1"; $r[$a] = $LASTEXITCODE }
cmd /c "taskkill /F /PID $(Get-Content C:\share\watch.pid) >nul 2>&1"; $r.kill = $LASTEXITCODE
cmd /c 'reg add HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\System /v DisableTaskMgr /t REG_DWORD /d 0 /f >nul 2>&1'; $r.policy = $LASTEXITCODE
try { [IO.File]::AppendAllText('C:\WorkshopKiosk\watch.ps1', '#'); $r.script = 0 } catch { $r.script = 1 }; $r | ConvertTo-Json | Set-Content C:\share\watch.json
'@ | Set-Content "$share\w.ps1"
foreach ($round in 'first sign-in', 'sign-in after a restart') {
    $rdp = Start-Process mstsc.exe -ArgumentList '/v:127.0.0.2 /w:1024 /h:768' -PassThru
    $up = Until 90 { (Kiosk 'student').Count -gt 0 }; Check $up "$round`: the kiosk starts by itself for a student without administrator rights" ((& query user 2>&1 | Out-String) -replace '\s+', ' ')
    if ($up) { Start-Sleep 8; $b = Browser $chrome 'c2' @{ Credential = $cred }; Check (Until 20 { $b.HasExited }) "$round`: Chrome of the student closes" }
    if ($up -and $round -eq 'first sign-in') {
        Check (Until 30 { (Policy 'student') -eq 1 }) 'Task Manager is off for the student' (Log)
        foreach ($time in 1, 2) { $r = Ended 'student' @{ Credential = $cred }; Check $r.ok "the student ends the kiosk, it comes back within 60 seconds ($time)" $r.text }
        Start-Sleep 15; $roots = @(Kiosk 'student' | Where-Object { $p = $_.ParentProcessId; -not (Kiosk 'student' | Where-Object { $_.ProcessId -eq $p }) }); Check ($roots.Count -eq 1) 'only one kiosk runs afterwards' $roots.Count
        $b = Browser $chrome 'c5' @{ Credential = $cred }; Check (Until 20 { $b.HasExited }) 'after it came back, Chrome of the student closes'
        "$((Watchdog)[0].ProcessId)" | Set-Content "$share\watch.pid"
        Start-Process powershell.exe -Credential $cred -WorkingDirectory $share -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File C:\share\w.ps1' -Wait; $s = Get-Content "$share\watch.json" -Raw | ConvertFrom-Json
        Check (@($s.PSObject.Properties | Where-Object { $_.Value -eq 0 }).Count -eq 0 -and (Watchdog).Count -eq 1 -and (Policy 'student') -eq 1) 'the student cannot stop the watchdog or turn Task Manager on' (($s | ConvertTo-Json) -replace '\s+', ' ')
        (Watchdog) | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }; Check (Until 75 { (Watchdog).Count -eq 1 }) 'a stopped watchdog is started again by Windows'
    }
    foreach ($k in Kiosk 'student') { & logoff $k.SessionId }; Check (Until 40 { (Kiosk 'student').Count -eq 0 }) "$round`: signed out"
    Stop-Process -Id $rdp.Id -Force -ErrorAction SilentlyContinue; Start-Sleep 3
}
# A teacher with administrator rights.
New-LocalUser teacher -Password $sec | Out-Null; Add-LocalGroupMember -SID S-1-5-32-544 -Member teacher
& cmdkey /generic:TERMSRV/127.0.0.3 "/user:$env:COMPUTERNAME\teacher" "/pass:$pw" | Out-Null; $rdp = Start-Process mstsc.exe -ArgumentList '/v:127.0.0.3 /w:1024 /h:768' -PassThru
$up = Until 90 { (Kiosk 'teacher').Count -gt 0 }; Check $up 'the kiosk starts for an administrator too'; Start-Sleep 25
Check ($up -and (Policy 'teacher') -ne 1) 'an administrator keeps Task Manager'
if ($up) { $r = Ended 'teacher' @{}; Check $r.ok 'an administrator ends the kiosk, it comes back too' $r.text }
foreach ($k in Kiosk 'teacher') { & logoff $k.SessionId }; Stop-Process -Id $rdp.Id -Force -ErrorAction SilentlyContinue; Until 40 { (Kiosk 'teacher').Count -eq 0 } | Out-Null
$b = Browser $chrome 'c3' @{ Credential = $cred }; Start-Sleep 8; Check (-not $b.HasExited) 'without the kiosk, Chrome of the student stays open'; Stop-Process -Id $b.Id -Force -ErrorAction SilentlyContinue
Check (@(Get-ChildItem 'C:\Users\student\AppData\Local\LabControlStudentAgent\pending' -Recurse -File -ErrorAction SilentlyContinue).Count -eq 0) 'closing without a class makes no records to send'
Start-Process $shell.CreateShortcut("$desk\Copy pairing code.lnk").TargetPath; Start-Sleep 3; Check ("$(Get-Clipboard)".Trim() -eq $code) 'the second shortcut copies the pairing code'
$wait = 'C:\Users\student\AppData\Local\LabControlStudentAgent\pending'; New-Item -ItemType Directory -Force $wait | Out-Null; Set-Content "$wait\x.json" '{}'
$sid = (Get-LocalUser student).SID.Value; $marked = @(Get-Content "$data\task-manager-off.txt"); Check ($marked.Count -eq 1 -and $marked[0] -eq $sid) 'the list for the removal names only the student' $marked.Count
function Offline { & reg.exe load HKU\look C:\Users\student\NTUSER.DAT *> $null; if ($LASTEXITCODE) { return 'not readable' }; & reg.exe query HKU\look\Software\Microsoft\Windows\CurrentVersion\Policies\System /v DisableTaskMgr *> $null; $v = if ($LASTEXITCODE) { 'on' } else { 'off' }; & reg.exe unload HKU\look *> $null; $v }
Until 40 { -not (Test-Path "Registry::HKEY_USERS\$sid") } | Out-Null; $was = Offline
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\remove.ps1" -NoQuestions 2>&1 | Out-String; $code9 = $LASTEXITCODE; Check ($o -match "1 records of this PC are not sent yet" -and (Test-Path "$wait\x.json")) "the removal says how many records wait"; Check ($code9 -eq 0 -and -not (Test-Path C:\WorkshopKiosk) -and -not (Test-Path $data) -and -not (Get-ScheduledTask -TaskName WorkshopKiosk -ErrorAction SilentlyContinue) -and -not (Test-Path "$desk\Workshop kiosk.lnk") -and -not (Get-Process $exe -ErrorAction SilentlyContinue)) 'remove takes everything away' $o.Trim()
Check ((Edges) -eq $edgeBefore) 'Edge has its old settings again' (Edges)
Check ($was -eq 'off' -and (Offline) -eq 'on') 'remove turns Task Manager on again, also when the student is signed out' "$was"
Start-Sleep 70; Check (-not (Get-ScheduledTask -TaskName WorkshopKioskWatch -ErrorAction SilentlyContinue) -and (Watchdog).Count -eq 0 -and -not (Get-Process $exe -ErrorAction SilentlyContinue)) 'a minute after the removal nothing has come back'
$b = Browser $chrome 'c4'; Start-Sleep 8; Check (-not $b.HasExited) 'after the removal, Chrome stays open'; Stop-Process -Id $b.Id -Force -ErrorAction SilentlyContinue
$r = Setup '2'; Check ($r.code -eq 0 -and (Pcs).Count -eq 1 -and (Pcs)[0].Split(' ')[1] -eq $first[0].Split(' ')[1] -and (Pcs)[0].Split(' ')[2] -ne $first[0].Split(' ')[2]) 'removed and installed again: the same PC 2, with a new key'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\remove.ps1" -NoQuestions 2>&1 | Out-Null
# A PC without Edge uses Chrome. This machine has both, so -Hide stands for a browser that is not there.
$chromePolicies = 'HKLM:\SOFTWARE\Policies\Google\Chrome'; if (-not (Test-Path $chromePolicies)) { New-Item $chromePolicies -Force | Out-Null }; Set-ItemProperty $chromePolicies IncognitoModeAvailability 0 -Type DWord
function Chromes { $p = Get-ItemProperty $chromePolicies; "$($p.IncognitoModeAvailability)/$($p.BrowserGuestModeEnabled)/$($p.BrowserAddPersonEnabled)" }
function Noted { "$(Get-Content "$data\browser.txt" -ErrorAction SilentlyContinue) $((Get-ChildItem $data -Filter *-policies.txt -ErrorAction SilentlyContinue).Name)" }
function Blocked { , @(Get-Content "$data\always-blocked.txt" -ErrorAction SilentlyContinue) }
function StartKiosk { if (-not (Get-Process $exe -ErrorAction SilentlyContinue)) { Start-Process $shell.CreateShortcut("$desk\Workshop kiosk.lnk").TargetPath }; Start-Sleep 8 }
function Firefoxes { @(Get-CimInstance Win32_Process -Filter "Name='firefox.exe'") }
function Firefox { Start-Process "$env:ProgramFiles\Mozilla Firefox\firefox.exe" -ArgumentList '-headless -no-remote -profile C:\share\f1 about:blank' -WorkingDirectory $share }
$chromeBefore = Chromes; New-Item -ItemType Directory "$share\f1" | Out-Null
$r = Setup '2' 'Edge,Chrome'; Check ($r.code -eq 1 -and $r.text -match 'Install Microsoft Edge or Google Chrome' -and -not (Test-Path C:\WorkshopKiosk) -and -not (Test-Path $data)) 'without Edge and Chrome the setup stops before anything is copied' $r.text.Trim()
$own = "$env:LOCALAPPDATA\Google\Chrome\Application"; New-Item -ItemType Directory -Force $own | Out-Null; Set-Content "$own\chrome.exe" 'made up'
$r = Setup '2' 'Edge,Chrome'; Check ($r.code -eq 1 -and $r.text -match 'for one account only') 'a Chrome of only one account does not count' $r.text.Trim(); Remove-Item $own -Recurse -Force
Firefox; Start-Sleep 8; Check ((Firefoxes).Count -gt 0) 'without the kiosk, Firefox stays open'; Get-Process firefox -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Until 10 { (Firefoxes).Count -eq 0 } | Out-Null
$r = Setup '2' 'Edge'; $list = Blocked
Check ($r.code -eq 0 -and $r.text -match 'so it uses Google Chrome' -and $r.text -match 'closes Edge, Firefox' -and $r.text -match 'guide \(Chrome\)' -and (Noted) -eq 'Chrome Chrome-policies.txt') 'without Edge, the setup uses Chrome and says so' $(if ($r.code) { $r.text } else { Noted })
Check ($list.Count -eq 14 -and $list -contains 'msedge.exe' -and $list -contains 'firefox.exe' -and $list -notcontains 'chrome.exe' -and (Get-Content "$data\never-blocked.txt") -eq 'chrome.exe') 'the list names Edge and Firefox, not Chrome' "$list"
Check ((Chromes) -eq '1/0/0' -and $chromeBefore -eq '0//' -and (Edges) -eq $edgeBefore) 'Chrome opens no Incognito, guest or new profile windows' "$chromeBefore then $(Chromes)"
StartKiosk; $c = Browser $chrome 'c6'; $b = Browser $edge 'e2'; Check (Until 20 { $b.HasExited }) 'without Edge in use, the kiosk closes Edge'
Firefox; Check (Until 20 { (Firefoxes).Count -eq 0 }) 'the kiosk closes Firefox'
Start-Sleep 5; Check (-not $c.HasExited -and (Firefoxes).Count -eq 0 -and (Get-Process $exe -ErrorAction SilentlyContinue)) 'Chrome stays open while the kiosk runs'; Stop-Process -Id $c.Id -Force -ErrorAction SilentlyContinue
# Edge was installed in between, then taken away again.
$r = Setup '2'; $list = Blocked; Check ($r.code -eq 0 -and $r.text -match 'This PC used Chrome until now' -and $r.text -match 'guide \(Edge\)' -and (Noted) -eq 'Edge Edge-policies.txt' -and $list -contains 'chrome.exe' -and $list -notcontains 'msedge.exe' -and -not (Test-Path "$data\never-blocked.txt")) 'with Edge there again, the next setup switches to Edge' $(if ($r.code) { $r.text } else { Noted })
Check ((Chromes) -eq $chromeBefore -and (Edges) -eq '1/0/0') 'Chrome has its old settings again, Edge has the new ones' "$(Chromes) and $(Edges)"
StartKiosk; $c = Browser $edge 'e3'; $b = Browser $chrome 'c7'; Check (Until 20 { $b.HasExited }) 'after the switch, Chrome closes'; Start-Sleep 5; Check (-not $c.HasExited) 'after the switch, Edge stays open'; Stop-Process -Id $c.Id -Force -ErrorAction SilentlyContinue
$r = Setup '2' 'Edge'; Check ($r.code -eq 0 -and $r.text -match 'This PC used Edge until now' -and (Noted) -eq 'Chrome Chrome-policies.txt' -and (Chromes) -eq '1/0/0' -and (Edges) -eq $edgeBefore) 'and back to Chrome' $(if ($r.code) { $r.text } else { "$(Noted) $(Chromes) $(Edges)" })
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\remove.ps1" -NoQuestions 2>&1 | Out-String; Check ($LASTEXITCODE -eq 0 -and $o -match 'Now open Chrome, Extensions' -and -not (Test-Path $data)) 'the removal names Chrome' $o.Trim()
Check ((Chromes) -eq $chromeBefore -and (Edges) -eq $edgeBefore) 'after the removal both browsers have their old settings' "$(Chromes) and $(Edges)"
New-Item -ItemType Directory $data | Out-Null; 'x' | Set-Content "$data\supabase.local.properties"; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'not from this kit') 'settings of another kiosk are not overwritten'
exit $script:failed
