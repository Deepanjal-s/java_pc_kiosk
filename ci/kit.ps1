# Tests the workshop kit's setup with made-up settings. No login; the class service is not reachable from here.
param($zip, $extension)
$ErrorActionPreference = 'Stop'; $script:failed = 0; $data = "$env:ProgramData\LabControlStudentAgent"; $exe = 'LabControlStudentAgent'; $desk = [Environment]::GetFolderPath('CommonDesktopDirectory')
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
function Until($seconds, $test) { for ($i = 0; $i -lt $seconds * 2; $i++) { if (& $test) { return $true }; Start-Sleep -Milliseconds 500 }; $false }
function Pids { Get-Process $args -ErrorAction SilentlyContinue | Sort-Object Id | ForEach-Object { $_.Id } }   # always used as @(Pids ...)
function Bridge { try { (Invoke-WebRequest 'http://127.0.0.1:48731/kiosk/policy' -Headers @{ Authorization = "Bearer $(Get-Content "$data\pairing-code.txt" -Raw)" } -UseBasicParsing -TimeoutSec 5).Content } catch { '' } }
function State { $w = Get-CimInstance Win32_Service -Filter "Name='LabControlKiosk'"; if ($w) { "$($w.StartName) $($w.StartMode) $($w.State)" } }
function Mode { "$(Get-Content "$data\mode.properties" -ErrorAction SilentlyContinue)" }
$ProgressPreference = 'SilentlyContinue'; Add-Content "$env:WINDIR\System32\drivers\etc\hosts" "`n127.0.0.1 vlgrrsmjezjnoimmwash.supabase.co"
$kit = 'E:\'; if (-not (Test-Path $kit)) { $kit = 'C:\' }; $kit += 'USB stick\kit'; New-Item -ItemType Directory -Force "$kit\program", "$kit\settings", "$kit\scripts" | Out-Null
Expand-Archive (Resolve-Path $zip) 'C:\unz'; Copy-Item "C:\unz\$exe" "$kit\program" -Recurse; Copy-Item $extension "$kit\edge-extension" -Recurse; Copy-Item "$PSScriptRoot\kit\*.ps1" "$kit\scripts"
$parts = @("$exe.exe", 'KioskSession.exe', 'KioskService.exe' | Where-Object { -not (Test-Path "$kit\program\$exe\$_") }); if ($parts) { Check $false 'the program has all its parts' "missing: $parts"; exit 1 }
Get-ChildItem "$kit\program", "$kit\edge-extension" -Recurse -File | ForEach-Object { "$((Get-FileHash -LiteralPath $_.FullName).Hash.ToLower())  $($_.FullName.Substring($kit.Length + 1))" } | Set-Content "$kit\scripts\checksums.txt"
# A service sees only the variables from the start of Windows. So the test gives its certificate to the service itself, after each setup.
function Setup($number, $hide, $more) {
    $n = @(if ($number) { "-Number", $number }); if ($hide) { $n += '-Hide', $hide }; if ($more) { $n += $more }
    $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\setup.ps1" -NoQuestions @n 2>&1 | Out-String; $r = [pscustomobject]@{ code = $LASTEXITCODE; text = $o; state = State }
    if (-not $r.code) { try { New-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Services\LabControlKiosk Environment -PropertyType MultiString -Value ([string[]]"JAVA_TOOL_OPTIONS=$env:JAVA_TOOL_OPTIONS") -Force | Out-Null; Restart-Service LabControlKiosk -ErrorAction SilentlyContinue; Start-Service LabControlKiosk } catch { Write-Host "INFO | the service did not start again: $_" } }
    $r
}
function Remove { $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\remove.ps1" -NoQuestions 2>&1 | Out-String; [pscustomobject]@{ code = $LASTEXITCODE; text = $o } }
function Watchdog { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*WorkshopKiosk\watch.ps1*' }) }
# What a removal has left behind: nothing, if all is well.
function Left {
    'C:\WorkshopKiosk', $data, "$desk\Workshop kiosk.lnk", "$desk\Copy pairing code.lnk", 'HKLM:\SYSTEM\CurrentControlSet\Services\LabControlKiosk', 'HKLM:\SYSTEM\CurrentControlSet\Services\EventLog\Application\LabControlKiosk' | Where-Object { Test-Path $_ }
    Get-Service LabControlKiosk -ErrorAction SilentlyContinue | ForEach-Object { 'the service' }; Get-ScheduledTask -TaskName 'WorkshopKiosk*' -ErrorAction SilentlyContinue | ForEach-Object { "task $($_.TaskName)" }
    Get-Process KioskService, KioskSession, $exe -ErrorAction SilentlyContinue | ForEach-Object { "process $($_.Name)" }; Watchdog | ForEach-Object { 'the watchdog' }
}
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
foreach ($c in '1A2B3C4G', '1A2B3C4', '') { $r = Setup '2' '' $(if ($c) { '-Mode', 'silent', '-ClassCode', $c } else { '-Mode', 'silent' }); Check ($r.code -eq 1 -and $r.text -match 'class code has 8 characters' -and -not (Test-Path C:\WorkshopKiosk) -and -not (Test-Path $data)) "the class code '$c' is refused before anything is changed" }
Add-Content "$kit\edge-extension\options.js" ' '; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'damaged') 'damaged stick is noticed'; Copy-Item "$extension\options.js" "$kit\edge-extension\options.js" -Force
# A made-up service with the name of a restore program. It is never started.
& sc.exe create DFServ binPath= C:\madeup.exe DisplayName= "Deep Freeze (made up)" | Out-Null
$r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'Switch the restore program off first' -and -not (Test-Path C:\WorkshopKiosk) -and -not (Test-Path $data)) 'a restore program stops the setup before anything is copied'
$r = Setup '2' '' '-Thawed'; Check ($r.text -match 'No connection to the server') 'if it is thawed, the setup goes on'
Check ($r.state -eq 'LocalSystem Manual Stopped' -and -not (Get-ScheduledTask -TaskName 'WorkshopKiosk*' -ErrorAction SilentlyContinue)) 'a first setup that stops at the server starts nothing' $r.state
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
$owners = @($data, "$data\private", "$data\pc.properties" | ForEach-Object { (Get-Acl $_).GetOwner([Security.Principal.SecurityIdentifier]).Value } | Sort-Object -Unique); Check ($owners.Count -eq 1 -and $owners[0] -eq 'S-1-5-32-544') 'the data folder belongs to the administrators, not to the account that made it' "$owners"
Check ((Mode) -ceq 'MODE=visible' -and $r.text -match 'Mode: students sign in') 'if nothing is said, the students sign in' (Mode)
$w = Get-CimInstance Win32_Service -Filter "Name='LabControlKiosk'"; $q = "$(& sc.exe qfailure LabControlKiosk) $(& sc.exe qfailureflag LabControlKiosk)" -replace '\s+', ' '
Check ($r.state -eq 'LocalSystem Auto Running' -and $w.ProcessId -and (Get-Process -Id $w.ProcessId).SessionId -eq 0) 'the setup starts the service: as LocalSystem, in session 0, automatic' $r.state
Check ([regex]::Matches($q, 'RESTART -- Delay = 5000').Count -eq 3 -and $q -match 'NONCRASH_FAILURES ?: ?TRUE') 'Windows starts it again after 5 seconds, every time' $q
Check (Until 60 { Bridge }) 'the extension can reach the kiosk, without any window' (Bridge)
Check (@(Pids $exe).Count -gt 0 -and -not (Get-Process $exe | Where-Object { $_.SessionId -ne 0 })) 'its Java program is in session 0 too'
Check (-not (Get-ChildItem C:\WorkshopKiosk -Recurse -File | Where-Object { Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue })) 'a kit from a download works, the copy has no mark'
Check ((Edges) -eq '1/0/0' -and $edgeBefore -eq '2//') 'Edge opens no InPrivate, guest or new profile windows' "$edgeBefore then $(Edges)"
$code = Get-Content "$data\pairing-code.txt" -Raw; $key = @(Get-Content "$data\pc.properties" | Where-Object { $_ -match '^PC_KEY=' })[0].Substring(7)
Check ($code -match '^[A-Za-z0-9_-]{43}$' -and $key -match '^[0-9a-f]{64}$') 'pairing code and own key are made'; Check (-not $r.text.Contains($key) -and -not $r.text.Contains($code)) 'neither is on the screen'
Check ((Test-Path "$desk\Workshop kiosk.lnk") -and (Test-Path "$desk\Copy pairing code.lnk")) 'both shortcuts are on the desktop'

# A student account without administrator rights.
$pw = 'Aa1!' + [guid]::NewGuid().ToString('N').Substring(0, 12); $sec = ConvertTo-SecureString $pw -AsPlainText -Force; New-LocalUser student -Password $sec | Out-Null; Add-LocalGroupMember -SID S-1-5-32-545 -Member student
$cred = [pscredential]::new("$env:COMPUTERNAME\student", $sec); $share = 'C:\share'; New-Item -ItemType Directory $share | Out-Null; & icacls $share /grant '*S-1-5-32-545:(OI)(CI)F' | Out-Null
# Runs a script as the student and gives back what it puts into $r. With -Inside it runs in the session of the signed-in student.
function AsStudent($text, [switch]$Inside) {
    Remove-Item "$share\r.json" -ErrorAction SilentlyContinue; $arguments = '-NoProfile -ExecutionPolicy Bypass -File C:\share\r.ps1'
    Set-Content "$share\r.ps1" "`$r = [ordered]@{}`n$text`n`$r | ConvertTo-Json | Set-Content C:\share\r.tmp; Move-Item -Force C:\share\r.tmp C:\share\r.json"
    if ($Inside) { Register-ScheduledTask -TaskName KitTest -Action (New-ScheduledTaskAction -Execute powershell.exe -Argument $arguments) -Principal (New-ScheduledTaskPrincipal -UserId "$env:COMPUTERNAME\student" -LogonType Interactive) -Force | Out-Null; Start-ScheduledTask -TaskName KitTest }
    else { Start-Process powershell.exe -Credential $cred -WorkingDirectory $share -ArgumentList $arguments -Wait }
    if (Until 90 { Test-Path "$share\r.json" }) { Get-Content "$share\r.json" -Raw | ConvertFrom-Json }
}
function Words($s) { ($s | ConvertTo-Json -Compress) -replace '\s+', ' ' }
$rights = @'
function Can($do) { try { & $do | Out-Null; 'yes' } catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; if ($e -is [UnauthorizedAccessException]) { 'denied' } else { $e.Message } } }
$d = "$env:ProgramData\LabControlStudentAgent"; $k = 'C:\WorkshopKiosk'
$r.use = Can { foreach ($f in 'pairing-code.txt', 'always-blocked.txt', 'browser.txt', 'workshop-kit.txt') { [IO.File]::ReadAllText("$d\$f") } }
foreach ($f in 'pc.properties', 'mode.properties', 'supabase.local.properties', 'private\service.log') { $r["read $f"] = Can { [IO.File]::ReadAllText("$d\$f") } }
$r['open private'] = Can { [IO.Directory]::GetFileSystemEntries("$d\private") }; $r['new file'] = Can { [IO.File]::WriteAllText("$d\new.txt", 'x') }; $r['new file in private'] = Can { [IO.File]::WriteAllText("$d\private\new.txt", 'x') }
foreach ($f in "$d\mode.properties", "$d\pc.properties", "$d\supabase.local.properties", "$d\pairing-code.txt", "$d\always-blocked.txt", "$k\watch.ps1", "$k\copy-code.cmd") { $r["change $f"] = Can { [IO.File]::AppendAllText($f, 'x') } }
'@
function Safe($s) { $s -and $s.use -eq 'yes' -and @($s.PSObject.Properties | Where-Object { $_.Name -ne 'use' -and $_.Value -ne 'denied' }).Count -eq 0 }
$s = AsStudent $rights; Check (Safe $s) 'a student reads what the kiosk needs, not the key, the mode or the private folder, and changes nothing' (Words $s)
# What runs for a person who is signed in, and how browsers fare.
function Kiosk($user) { @(Get-CimInstance Win32_Process -Filter "Name='KioskSession.exe'" | Where-Object { (Invoke-CimMethod -InputObject $_ -MethodName GetOwner -ErrorAction SilentlyContinue).User -eq $user }) }
$chrome = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"; $edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
function Browser($path, $name, $as = @{}) { $arguments = "--headless=new --no-sandbox --remote-debugging-port=0 --user-data-dir=C:\share\$name about:blank"; Start-Process $path -ArgumentList $arguments -WorkingDirectory $share -PassThru @as }
$shell = New-Object -ComObject WScript.Shell; $target = $shell.CreateShortcut("$desk\Workshop kiosk.lnk").TargetPath
Start-Process $target; Check ((Split-Path $target -Leaf) -eq 'KioskSession.exe' -and (Until 30 { (Kiosk $env:USERNAME).Count -gt 0 })) 'the shortcut starts the window of the kiosk' $target
Start-Sleep 5; $n = (Kiosk $env:USERNAME).Count; Start-Process $target; Start-Sleep 6; Check ($n -and (Kiosk $env:USERNAME).Count -eq $n) 'a second click does not start a second one' "$n"
$bad = 0; try { Invoke-WebRequest 'http://127.0.0.1:48731/kiosk/policy' -Headers @{ Authorization = 'Bearer wrong' } -UseBasicParsing | Out-Null } catch { $bad = [int]$_.Exception.Response.StatusCode }; Check ($bad -eq 401) 'a wrong code is refused' $bad
$ok = Until 30 { (Get-Content "$dir\seen.txt" -ErrorAction SilentlyContinue | Select-Object -Last 1) -eq 'true' }; Check $ok 'the running kiosk tells the server that PC 2 is on'
$old = @(Pids KioskService KioskSession $exe); $r = Setup ''; Check ($r.code -eq 0 -and $old.Count -ge 3 -and -not (Get-Process -Id $old -ErrorAction SilentlyContinue) -and $r.state -eq 'LocalSystem Auto Running') 'setup closes a running kiosk by itself and starts the new one' $(if ($r.code) { $r.text } else { $r.state })
Check ($r.text -match 'This is PC 2' -and (Get-Content "$data\pairing-code.txt" -Raw) -eq $code) 'second setup keeps the number and the pairing code'
Check ((Pcs).Count -eq 1 -and (Pcs)[0].Split(' ')[1] -eq $first[0].Split(' ')[1]) 'still one PC, with the same id'
# The kiosk starts by itself, and closes the listed browsers before anyone joins a class.
$t = Get-ScheduledTask -TaskName WorkshopKiosk; Check ($t.Triggers[0].CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger' -and -not $t.Triggers[0].UserId -and $t.Principal.GroupId -match 'Users' -and $t.Actions[0].Execute -eq $target) 'the kiosk starts at every sign-in of every account, without a console window' "$($t.Principal.GroupId) $($t.Actions[0].Execute)"
$s = AsStudent @'
foreach ($a in '/change /tn WorkshopKiosk /disable', '/delete /tn WorkshopKiosk /f') { cmd /c "schtasks $a >nul 2>&1"; $r[$a] = $LASTEXITCODE }
'@
Check ($s -and @($s.PSObject.Properties | Where-Object { $_.Value -eq 0 }).Count -eq 0 -and (Get-ScheduledTask -TaskName WorkshopKiosk).State -ne 'Disabled') 'a student cannot switch the start off' (Words $s)
Until 60 { Bridge } | Out-Null; $b = Browser $chrome 'c1'; Check (Until 15 { $b.HasExited }) 'Chrome closes although nobody has joined a class'
$b = Browser $edge 'e1'; Start-Sleep 8; Check (-not $b.HasExited) 'Edge stays open'; Stop-Process -Id $b.Id -Force -ErrorAction SilentlyContinue

# Silent: a wrong code changes nothing, the right one may have small letters and dashes.
$r = Setup '' '' ('-Mode', 'silent', '-ClassCode', 'FFFFFFFF'); Check ($r.code -eq 1 -and $r.text -match 'There is no class with this code' -and (Mode) -ceq 'MODE=visible' -and (Test-Path "$desk\Workshop kiosk.lnk")) 'a wrong class code is refused, the PC stays as it was' $r.text.Trim()
Check (Until 60 { Bridge }) 'and its kiosk goes on' (State)
$r = Setup '' '' ('-Mode', 'silent', '-ClassCode', '1a2b-3c4d'); Check ($r.code -eq 0 -and $r.text -match 'Mode: silent' -and $r.text -match 'Class: 8 A' -and $r.text -match 'only while the teacher has that class open') 'from visible to silent, the setup names the class' $(if ($r.code) { $r.text })
Check ((Mode) -ceq 'MODE=silent CLASS_CODE=1A2B3C4D' -and -not (Test-Path "$desk\Workshop kiosk.lnk") -and (Test-Path "$desk\Copy pairing code.lnk")) 'silent: the code is noted, the shortcut of the window is gone' (Mode)
# A real sign-in of the student account, twice: first silent, then visible. The second one stands for the restart too.
Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 0; Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' UserAuthentication 0
Start-Service TermService; Add-LocalGroupMember -SID S-1-5-32-555 -Member student
New-Item -Force 'HKCU:\Software\Microsoft\Terminal Server Client' | Out-Null; Set-ItemProperty 'HKCU:\Software\Microsoft\Terminal Server Client' AuthenticationLevelOverride 0 -Type DWord
& cmdkey /generic:TERMSRV/127.0.0.2 "/user:$env:COMPUTERNAME\student" "/pass:$pw" | Out-Null
function Policy($user) { $sid = (Get-LocalUser $user).SID.Value; (Get-ItemProperty "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Policies\System" -ErrorAction SilentlyContinue).DisableTaskMgr }
function Log { "$(Get-Content C:\WorkshopKiosk\watch.log -ErrorAction SilentlyContinue)" }
function SignIn($round) {
    $script:rdp = Start-Process mstsc.exe -ArgumentList '/v:127.0.0.2 /w:1024 /h:768' -PassThru
    $up = Until 90 { (Kiosk 'student').Count -gt 0 }; Check $up "$round`: the kiosk starts by itself for a student without administrator rights" ((& query user 2>&1 | Out-String) -replace '\s+', ' ')
    if ($up) { Start-Sleep 8; $b = Browser $chrome 'c2' @{ Credential = $cred }; Check (Until 20 { $b.HasExited }) "$round`: Chrome of the student closes" }
    $up
}
function SignOut($round) { foreach ($k in Kiosk 'student') { & logoff $k.SessionId }; Check (Until 40 { (Kiosk 'student').Count -eq 0 }) "$round`: signed out"; Stop-Process -Id $rdp.Id -Force -ErrorAction SilentlyContinue; Start-Sleep 3 }
function Ended($who, $as) {   # ends the part in the session the way that person can, looks at Chrome meanwhile, and measures how long it stays away
    $before = @((Kiosk $who).ProcessId); Start-Process cmd.exe -ArgumentList "/c taskkill /F /IM KioskSession.exe /FI `"USERNAME eq $who`"" -WorkingDirectory $share -Wait @as
    $gone = Until 5 { -not (Get-Process -Id $before -ErrorAction SilentlyContinue) }; $clock = [Diagnostics.Stopwatch]::StartNew()
    $b = Browser $chrome "away-$who" @as; $closed = (Until 9 { $b.HasExited }) -and (Kiosk $who).Count -eq 0
    $back = Until 60 { (Kiosk $who).Count -gt 0 }; [pscustomobject]@{ ok = $gone -and $closed -and $back; text = "gone=$gone, Chrome closed meanwhile=$closed, back=$back after $([int]$clock.Elapsed.TotalSeconds) s $(Log)" }
}
function Killed($id, $what) {   # an administrator ends one program of the service
    if (-not $id) { Check $false $what 'it does not run'; return }
    $all = @($id) + @(Pids $exe); $clock = [Diagnostics.Stopwatch]::StartNew(); Stop-Process -Id $id -Force
    $gone = Until 10 { -not (Get-Process -Id $all -ErrorAction SilentlyContinue) }; $back = Until 50 { Bridge }; Check ($gone -and $back) $what "all ended=$gone, back=$back after $([int]$clock.Elapsed.TotalSeconds) s"
}
# What is to be seen in the student's own session. Windows notes every tray icon of an account in the registry.
$look = @'
$own = (Get-Process -Id $PID).SessionId; $k = @(Get-Process KioskSession -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $own })
$r.session = $own; $r.running = $k.Count; $r.windows = @($k | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero }).Count; $r.title = "$($k | ForEach-Object { $_.MainWindowTitle })".Trim()
$r.other = @(Get-Process LabControlStudentAgent, KioskService -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $own }).Count
$r.tray = @(Get-ChildItem 'HKCU:\Control Panel\NotifyIconSettings' -ErrorAction SilentlyContinue | Where-Object { (Get-ItemProperty $_.PSPath).ExecutablePath -like '*KioskSession*' }).Count
'@
$attack = @'
foreach ($id in $ids) {
    $r["taskkill $id"] = "$(cmd /c "taskkill /F /PID $id 2>&1")"
    $r["Stop-Process $id"] = try { Stop-Process -Id $id -Force -ErrorAction Stop; 'done' } catch { "$($_.Exception)" }
}
foreach ($a in 'stop LabControlKiosk', 'delete LabControlKiosk', 'config LabControlKiosk start= disabled') { $r["sc $a"] = "$(cmd /c "sc.exe $a 2>&1")" }
$r['Stop-Service'] = try { Stop-Service LabControlKiosk -Force -ErrorAction Stop; 'done' } catch { "$($_.Exception)" }
'@
$watchAttack = @'
foreach ($a in '/end /tn WorkshopKioskWatch', '/change /tn WorkshopKioskWatch /disable', '/delete /tn WorkshopKioskWatch /f') { cmd /c "schtasks $a >nul 2>&1"; $r[$a] = $LASTEXITCODE }
cmd /c "taskkill /F /PID $watch >nul 2>&1"; $r.kill = $LASTEXITCODE
cmd /c 'reg add HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\System /v DisableTaskMgr /t REG_DWORD /d 0 /f >nul 2>&1'; $r.policy = $LASTEXITCODE
'@
$round = 'first sign-in, silent'
if (SignIn $round) {
    $s = AsStudent $look -Inside; Check ($s.running -ge 1 -and $s.windows -eq 0 -and $s.tray -eq 0 -and $s.other -eq 0) 'silent: the student has no window and no tray icon of the kiosk' (Words $s)
    Check (Until 130 { @(Get-Content "$dir\joins.txt" -ErrorAction SilentlyContinue) -contains '1A2B3C4D join' }) 'silent: the kiosk asked the server for the class with the code'
    Check (Until 130 { (Bridge) -match '"session"' }) 'silent: the PC is in the class, the extension gets a session' (Bridge)
    Check (Until 30 { (Policy 'student') -eq 1 }) 'Task Manager is off for the student' (Log)
    $r = Ended 'student' @{ Credential = $cred }; Check $r.ok 'the student ends the kiosk: Chrome still closes, and it comes back within 60 seconds' $r.text
    Start-Sleep 15; $roots = @(Kiosk 'student' | Where-Object { $p = $_.ParentProcessId; -not (Kiosk 'student' | Where-Object { $_.ProcessId -eq $p }) }); Check ($roots.Count -eq 1) 'only one runs afterwards' $roots.Count
    $ids = @(Pids KioskService $exe); $s = AsStudent ("`$ids = $($ids -join ', ')`n$attack") -Inside; $let = @($s.PSObject.Properties | Where-Object { $_.Value -notmatch 'Access is denied' })
    Check ($s -and $ids.Count -ge 2 -and $let.Count -eq 0) 'the student cannot end, stop, delete or switch off the service: "Access is denied" every time' $(if ($let) { $let | ForEach-Object { "$($_.Name): $($_.Value)" } } else { "$(@($s.PSObject.Properties).Count) tries" })
    Check ("$ids" -eq "$(@(Pids KioskService $exe))" -and (Bridge) -and (State) -eq 'LocalSystem Auto Running') 'the same programs still run, and the extension reaches them' "$ids then $(@(Pids KioskService $exe)), $(State)"
    $s = AsStudent ("`$watch = $(@(Watchdog)[0].ProcessId)`n$watchAttack") -Inside
    Check ($s -and @($s.PSObject.Properties | Where-Object { $_.Value -eq 0 }).Count -eq 0 -and (Watchdog).Count -eq 1 -and (Policy 'student') -eq 1) 'the student cannot stop the watchdog or turn Task Manager on' (Words $s)
    # The watchdog is away while the service comes back: Windows alone does that.
    (Watchdog) | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }; $clock = [Diagnostics.Stopwatch]::StartNew(); $service = @(Pids KioskService)[0]
    Killed (Get-CimInstance Win32_Process -Filter "Name='$exe.exe'" | Where-Object { $_.ParentProcessId -eq $service }).ProcessId 'an administrator ends the Java program, it comes back within 60 seconds'
    Killed @(Pids KioskService)[0] 'an administrator ends the service, Java ends with it, and both come back within 60 seconds'
    Check (Until (75 - [Math]::Min(70, [int]$clock.Elapsed.TotalSeconds)) { (Watchdog).Count -eq 1 }) 'a stopped watchdog is started again by Windows'
    # The watchdog can be so quick that Stop-Service finds the service running again and calls that a failure. The log of the service tells.
$ends = { @(Select-String 'kiosk stopped with the service' "$data\private\service.log" -SimpleMatch).Count }; $n = & $ends
Stop-Service LabControlKiosk -ErrorAction SilentlyContinue; Check (Until 20 { (& $ends) -gt $n }) 'an administrator can stop the service' (Get-Content "$data\private\service.log" -Tail 4); Check (Until 45 { (State) -match 'Running' }) 'a stopped service is started again by the watchdog' (Log)
}
SignOut $round
$r = Setup '' '' ('-Mode', 'visible'); Check ($r.code -eq 0 -and $r.text -match 'Mode: students sign in' -and (Mode) -ceq 'MODE=visible' -and (Test-Path "$desk\Workshop kiosk.lnk")) 'from silent back to visible, the shortcut is there again' $(if ($r.code) { $r.text } else { Mode })
$round = 'sign-in after a restart, visible'
if (SignIn $round) {
    $s = AsStudent $look -Inside; Check ($s.windows -ge 1 -and $s.title -match '^Lab Control Student Kiosk - PC 2' -and $s.other -eq 0) 'visible: the student sees the window of PC 2' (Words $s)
    if (-not $s.tray) { Write-Host 'INFO | no tray icon is noted for the visible kiosk either, so the silent check of the tray icon says nothing' }
    Check ((Bridge) -and (Bridge) -notmatch '"session"') 'visible: nobody is in a class before the sign-in' (Bridge)
    $r = Ended 'student' @{ Credential = $cred }; Check $r.ok 'the student ends the window: Chrome still closes, and it comes back within 60 seconds' $r.text
}
SignOut $round
# A teacher with administrator rights.
New-LocalUser teacher -Password $sec | Out-Null; Add-LocalGroupMember -SID S-1-5-32-544 -Member teacher
& cmdkey /generic:TERMSRV/127.0.0.3 "/user:$env:COMPUTERNAME\teacher" "/pass:$pw" | Out-Null; $rdp = Start-Process mstsc.exe -ArgumentList '/v:127.0.0.3 /w:1024 /h:768' -PassThru
$up = Until 90 { (Kiosk 'teacher').Count -gt 0 }; Check $up 'the kiosk starts for an administrator too'; Start-Sleep 25
Check ($up -and (Policy 'teacher') -ne 1) 'an administrator keeps Task Manager'
if ($up) { $r = Ended 'teacher' @{}; Check $r.ok 'an administrator ends the window, it comes back too' $r.text }
foreach ($k in Kiosk 'teacher') { & logoff $k.SessionId }; Stop-Process -Id $rdp.Id -Force -ErrorAction SilentlyContinue; Until 40 { (Kiosk 'teacher').Count -eq 0 } | Out-Null
$b = Browser $chrome 'c3' @{ Credential = $cred }; Check ((Until 20 { $b.HasExited }) -and (Kiosk 'student').Count -eq 0) 'Chrome of the student closes also when the student has no window of the kiosk'
Write-Host "INFO | records at the server: $(@(Get-Content "$dir\events.txt" -ErrorAction SilentlyContinue).Count) calls, of these with PC 2: $(@(Get-Content "$dir\events.txt" -ErrorAction SilentlyContinue | Where-Object { $_ -match '"PC 2"' }).Count)"
$wait = 'C:\Users\student\AppData\Local\LabControlStudentAgent\pending'; $own = "$data\private\pending"
Check ((Until 20 { -not (Get-ChildItem $own -Recurse -File -Filter *.json -ErrorAction SilentlyContinue) }) -and -not (Test-Path $wait)) 'no records wait on the PC, and none were put into the account of the student'
Start-Process $shell.CreateShortcut("$desk\Copy pairing code.lnk").TargetPath; Start-Sleep 3; Check ("$(Get-Clipboard)".Trim() -eq $code) 'the second shortcut copies the pairing code'
# One record of the service, one that an older kiosk left.
New-Item -ItemType Directory -Force $wait, "$own\made-up" | Out-Null; Set-Content "$wait\x.json" '{}'; Set-Content "$own\made-up\y.json" '{}'
$sid = (Get-LocalUser student).SID.Value; $marked = @(Get-Content "$data\task-manager-off.txt"); Check ($marked.Count -eq 1 -and $marked[0] -eq $sid) 'the list for the removal names only the student' $marked.Count
function Offline { & reg.exe load HKU\look C:\Users\student\NTUSER.DAT *> $null; if ($LASTEXITCODE) { return 'not readable' }; & reg.exe query HKU\look\Software\Microsoft\Windows\CurrentVersion\Policies\System /v DisableTaskMgr *> $null; $v = if ($LASTEXITCODE) { 'on' } else { 'off' }; & reg.exe unload HKU\look *> $null; $v }
Until 40 { -not (Test-Path "Registry::HKEY_USERS\$sid") } | Out-Null; $was = Offline
$r = Remove; $clock = [Diagnostics.Stopwatch]::StartNew(); Check ($r.text -match '1 records of this PC are not sent yet' -and $r.text -match '1 records of an older kiosk' -and (Test-Path "$wait\x.json")) 'the removal says how many records wait'
Check ($r.code -eq 0 -and -not @(Left)) 'remove takes everything away, visible' "$(@(Left) -join ', ') $($r.text.Trim())"
Check ((Edges) -eq $edgeBefore) 'Edge has its old settings again' (Edges)
Check ($was -eq 'off' -and (Offline) -eq 'on') 'remove turns Task Manager on again, also when the student is signed out' "$was"
$b = Browser $chrome 'c4'; Start-Sleep 8; Check (-not $b.HasExited) 'after the removal, Chrome stays open'; Stop-Process -Id $b.Id -Force -ErrorAction SilentlyContinue
Start-Sleep ([Math]::Max(0, 70 - [int]$clock.Elapsed.TotalSeconds)); Check (-not @(Left)) 'a minute after the removal nothing has come back' (@(Left) -join ', ')
$r = Setup '2' '' ('-Mode', 'silent', '-ClassCode', '1a2b 3c4d'); Check ($r.code -eq 0 -and (Pcs).Count -eq 1 -and (Pcs)[0].Split(' ')[1] -eq $first[0].Split(' ')[1] -and (Pcs)[0].Split(' ')[2] -ne $first[0].Split(' ')[2]) 'removed and installed again, now silent: the same PC 2, with a new key' $(if ($r.code) { $r.text })
# What an older kit leaves: all files open to students, its own start file and task, and the record in the account of the student.
& icacls.exe $data /grant '*S-1-5-32-545:(OI)(CI)RX' | Out-Null; Set-Content C:\WorkshopKiosk\start.cmd '@rem'; Set-ScheduledTask -TaskName WorkshopKiosk -Action (New-ScheduledTaskAction -Execute cmd.exe -Argument '/c C:\WorkshopKiosk\start.cmd') | Out-Null
$before = AsStudent $rights; $r = Setup ''; $s = AsStudent $rights
Check ($r.code -eq 0 -and $r.text -match '1 records of the older kiosk are not sent yet, and the new kiosk will not send them' -and -not (Test-Path C:\WorkshopKiosk\start.cmd) -and (Get-ScheduledTask -TaskName WorkshopKiosk).Actions[0].Execute -like '*\KioskSession.exe') 'over an older kit: the setup says how many records stay behind, start file and task are replaced' $(if ($r.code) { $r.text })
Check ($before.'read mode.properties' -eq 'yes' -and (Safe $s)) 'and the key is closed to students from then on' (Words $s)
Check ((Mode) -ceq 'MODE=silent CLASS_CODE=1A2B3C4D' -and $r.text -match 'Class: 8 A' -and -not (Test-Path "$desk\Workshop kiosk.lnk")) 'a setup without a mode keeps silent and the code' (Mode)
$r = Remove; Check ($r.code -eq 0 -and -not @(Left)) 'remove takes everything away, silent' "$(@(Left) -join ', ') $($r.text.Trim())"
# A PC without Edge uses Chrome. This machine has both, so -Hide stands for a browser that is not there.
$chromePolicies = 'HKLM:\SOFTWARE\Policies\Google\Chrome'; if (-not (Test-Path $chromePolicies)) { New-Item $chromePolicies -Force | Out-Null }; Set-ItemProperty $chromePolicies IncognitoModeAvailability 0 -Type DWord
function Chromes { $p = Get-ItemProperty $chromePolicies; "$($p.IncognitoModeAvailability)/$($p.BrowserGuestModeEnabled)/$($p.BrowserAddPersonEnabled)" }
function Noted { "$(Get-Content "$data\browser.txt" -ErrorAction SilentlyContinue) $((Get-ChildItem $data -Filter *-policies.txt -ErrorAction SilentlyContinue).Name)" }
function Blocked { , @(Get-Content "$data\always-blocked.txt" -ErrorAction SilentlyContinue) }
function Ready { Until 60 { Bridge } | Out-Null; Start-Sleep 3 }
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
Ready; $c = Browser $chrome 'c6'; $b = Browser $edge 'e2'; Check (Until 20 { $b.HasExited }) 'without Edge in use, the kiosk closes Edge'
Firefox; Check (Until 20 { (Firefoxes).Count -eq 0 }) 'the kiosk closes Firefox'
Start-Sleep 5; Check (-not $c.HasExited -and (Firefoxes).Count -eq 0 -and (Get-Process $exe -ErrorAction SilentlyContinue)) 'Chrome stays open while the kiosk runs'; Stop-Process -Id $c.Id -Force -ErrorAction SilentlyContinue
# Edge was installed in between, then taken away again.
$r = Setup '2'; $list = Blocked; Check ($r.code -eq 0 -and $r.text -match 'This PC used Chrome until now' -and $r.text -match 'guide \(Edge\)' -and (Noted) -eq 'Edge Edge-policies.txt' -and $list -contains 'chrome.exe' -and $list -notcontains 'msedge.exe' -and -not (Test-Path "$data\never-blocked.txt")) 'with Edge there again, the next setup switches to Edge' $(if ($r.code) { $r.text } else { Noted })
Check ((Chromes) -eq $chromeBefore -and (Edges) -eq '1/0/0') 'Chrome has its old settings again, Edge has the new ones' "$(Chromes) and $(Edges)"
Ready; $c = Browser $edge 'e3'; $b = Browser $chrome 'c7'; Check (Until 20 { $b.HasExited }) 'after the switch, Chrome closes'; Start-Sleep 5; Check (-not $c.HasExited) 'after the switch, Edge stays open'; Stop-Process -Id $c.Id -Force -ErrorAction SilentlyContinue
$r = Setup '2' 'Edge'; Check ($r.code -eq 0 -and $r.text -match 'This PC used Edge until now' -and (Noted) -eq 'Chrome Chrome-policies.txt' -and (Chromes) -eq '1/0/0' -and (Edges) -eq $edgeBefore) 'and back to Chrome' $(if ($r.code) { $r.text } else { "$(Noted) $(Chromes) $(Edges)" })
$r = Remove; Check ($r.code -eq 0 -and $r.text -match 'Now open Chrome, Extensions' -and -not (Test-Path $data)) 'the removal names Chrome' $r.text.Trim()
Check ((Chromes) -eq $chromeBefore -and (Edges) -eq $edgeBefore) 'after the removal both browsers have their old settings' "$(Chromes) and $(Edges)"
New-Item -ItemType Directory $data | Out-Null; 'x' | Set-Content "$data\supabase.local.properties"; $r = Setup '2'; Check ($r.code -eq 1 -and $r.text -match 'not from this kit') 'settings of another kiosk are not overwritten'
exit $script:failed
