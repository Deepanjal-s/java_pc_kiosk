# Sets up one lab PC: installs the kiosk and registers the PC with its number. Run as administrator.
# The kit holds no login. The key the PC makes for itself is never shown.
# -Mode visible: students sign in to their class. -Mode silent -ClassCode 1A2B3C4D: no window, the PC itself is in that class.
# Without them a second setup keeps what the PC has.
# -Hide is only for our test: it treats Edge, or "Edge,Chrome", as not installed.
param([string]$Number, [string]$Mode, [string]$ClassCode, [switch]$NoQuestions, [switch]$Thawed, [string]$Hide)
$ErrorActionPreference = 'Stop'
$kit = Split-Path $PSScriptRoot; $target = 'C:\WorkshopKiosk'; $data = Join-Path $env:ProgramData 'LabControlStudentAgent'
function Stop-Setup($text) {
    # The watchdog of an earlier setup goes on. It also starts the service, if that is there.
    if (Get-ScheduledTask -TaskName WorkshopKioskWatch -ErrorAction SilentlyContinue) { if ($task) { Register-ScheduledTask @task -Force | Out-Null }; Enable-ScheduledTask -TaskName WorkshopKioskWatch | Out-Null; Start-ScheduledTask -TaskName WorkshopKioskWatch }
    Write-Host "`nSTOP: $text" -ForegroundColor Red; exit 1
}
# The main version of a browser that is installed for all accounts, 0 if it is not there.
function Get-Version($name, $path) {
    if ($Hide -match $name) { return 0 }
    $found = @(${env:ProgramFiles(x86)}, $env:ProgramFiles | ForEach-Object { "$_\$path" } | Where-Object { Test-Path -LiteralPath $_ })
    if ($found) { (Get-Item -LiteralPath $found[0]).VersionInfo.FileMajorPart } else { 0 }
}
# Administrators and SYSTEM may do everything, others only what is named here.
function Set-Rights($path, [string[]]$others = @()) {
    & icacls.exe $path /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' @others | Out-Null
    if ($LASTEXITCODE) { Stop-Setup "Could not set the access rights of $path." }
}
function Invoke-Kiosk {
    $ErrorActionPreference = 'Continue'
    $text = (& "$target\LabControlStudentAgent\LabControlStudentAgent.exe" @args 2>$null | Out-String).Trim()
    [pscustomobject]@{ ok = $LASTEXITCODE -eq 0; text = $text }
}
try {
    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { Stop-Setup 'A rule of the school limits PowerShell on this PC. The kiosk cannot be set up here. Ask the school IT.' }
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { Stop-Setup 'Right-click 1-SET-UP-THIS-PC.bat and choose "Run as administrator".' }
    if (-not [Environment]::Is64BitProcess) { Stop-Setup 'This PC has a 32-bit Windows. The kiosk needs 64 bits. Use another PC.' }
    # Edge if it is there, otherwise Chrome.
    $edge = Get-Version 'Edge' 'Microsoft\Edge\Application\msedge.exe'; $chrome = Get-Version 'Chrome' 'Google\Chrome\Application\chrome.exe'
    if ($edge -ge 120) { $browser = 'Edge'; $other = 'Chrome' }
    elseif ($chrome -ge 120) { $browser = 'Chrome'; $other = 'Edge'; Write-Host "Microsoft Edge is $(if ($edge) { 'too old' } else { 'not installed' }) on this PC, so it uses Google Chrome." }
    elseif ($edge) { Stop-Setup 'Microsoft Edge is too old. Open edge://settings/help, let it update, then run this file again.' }
    elseif ($chrome) { Stop-Setup 'Google Chrome is too old. Open chrome://settings/help, let it update, then run this file again.' }
    elseif (Test-Path "$(Split-Path $env:PUBLIC)\*\AppData\Local\Google\Chrome\Application\chrome.exe" -ErrorAction SilentlyContinue) { Stop-Setup 'Google Chrome is installed for one account only, that does not count. Install Google Chrome or Microsoft Edge for all users, then run this file again.' }
    else { Stop-Setup 'Install Microsoft Edge or Google Chrome for all users first, then run this file again. This PC has neither.' }
    if ((Get-PSDrive C).Free -lt 500MB) { Stop-Setup 'Less than 500 MB are free on drive C. Free some space first.' }
    # A restore program would take the kiosk away at the next restart. It is only looked for, never changed.
    $restore = @(Get-Service DFServ, SHDSERV -ErrorAction SilentlyContinue | ForEach-Object { $_.DisplayName })
    $restore += @(Get-CimInstance Win32_SystemDriver -Filter "Name='DeepFrz'" | ForEach-Object { 'Deep Freeze' })
    if ((Get-CimInstance -Namespace root\standardcimv2\embedded -ClassName UWF_Filter -ErrorAction SilentlyContinue).CurrentEnabled) { $restore += 'Windows Unified Write Filter' }
    if ($restore) {
        Write-Host "This PC has a program that undoes changes at a restart: $(($restore | Sort-Object -Unique) -join ', ')." -ForegroundColor Yellow
        if (-not $Thawed -and ($NoQuestions -or (Read-Host 'Is it switched off (thawed) right now? Type THAWED to go on').Trim() -ne 'THAWED')) { Stop-Setup 'Switch the restore program off first, restart, run this file again, and switch it on again afterwards. Nothing was changed.' }
    }
    # An administrator can end every block, so students need a standard account. Nothing is changed here.
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $admins = @(try { $all = @(Get-LocalGroupMember -SID S-1-5-32-544 | ForEach-Object { $_.SID.Value }); Get-LocalUser | Where-Object { $_.Enabled -and $_.SID.Value -in $all -and $_.SID.Value -ne $me -and $_.SID.Value -notlike '*-500' } | ForEach-Object { $_.Name } } catch { '(the list could not be read, please check it yourself)' })
    if ($admins) { Write-Host "ATTENTION: these accounts are administrators: $($admins -join ', '). If students use one of them, they can switch the kiosk off." -ForegroundColor Yellow }
    foreach ($line in Get-Content "$kit\scripts\checksums.txt") {
        $sum, $file = $line -split '  ', 2
        if (-not (Test-Path -LiteralPath "$kit\$file") -or (Get-FileHash -LiteralPath "$kit\$file" -Algorithm SHA256).Hash -ne $sum) { Stop-Setup "A file on the USB stick is damaged or missing: $file. Copy the kit again." }
    }
    if (Get-ScheduledTask -TaskName LabControlStudentAgent -ErrorAction SilentlyContinue) { Stop-Setup 'Another kiosk is already installed on this PC. Call Deepanjal.' }

    $settings = "$kit\settings\school.properties"
    if (-not (Test-Path -LiteralPath $settings)) { Stop-Setup 'The file settings\school.properties is missing on the USB stick.' }
    $values = @{}; foreach ($line in Get-Content -LiteralPath $settings) { if ($line -match '^\s*([A-Z_]+)\s*=\s*(.+)$') { $values[$Matches[1]] = $Matches[2].Trim() } }
    if ("$($values.SUPABASE_URL)$($values.SUPABASE_PUBLISHABLE_KEY)" -like '*PLACEHOLDER*' -or $values.SUPABASE_PUBLISHABLE_KEY -notmatch '^sb_publishable_[A-Za-z0-9_-]+$') { Stop-Setup 'settings\school.properties is not finished. Open it with Notepad and put in the address and the publishable key of the school.' }
    if ($values.Keys | Where-Object { $_ -notin 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY' }) { Stop-Setup 'settings\school.properties may hold only the address and the publishable key. Remove the other lines.' }
    $school = switch -Regex ($values.SUPABASE_URL) { '^https://kvwjpzowmqhwlehrbxwx\.supabase\.co/?$' { 'PVN Hostel' } '^https://vlgrrsmjezjnoimmwash\.supabase\.co/?$' { 'TEST DATABASE, not the school' } default { Stop-Setup 'The address in settings\school.properties is not PVN Hostel.' } }
    Write-Host "School: $school"

    $registered = "$data\pc.properties"; $current = ''
    if (Test-Path $registered) { $current = @(Get-Content -LiteralPath $registered | ForEach-Object { if ($_ -match '^PC_NAME=(.+)$') { $Matches[1] } })[0] }
    if (-not $Number -and -not $NoQuestions) {
        $question = if ($current) { "Number of this PC (it is $current now, press Enter to keep it)" } else { 'Number of this PC, for example 2' }
        $Number = (Read-Host $question).Trim()
    }
    if (-not $Number) { $Number = $current }
    if ($Number -notmatch '^[A-Za-z0-9]([A-Za-z0-9 _-]{0,28}[A-Za-z0-9])?$') { Stop-Setup 'Type the number of this PC, for example 2.' }
    # Without the file the students sign in, as in the older kit.
    $present = 'visible'; $presentCode = ''
    foreach ($line in @(Get-Content "$data\mode.properties" -ErrorAction SilentlyContinue)) { if ($line -match '^MODE=(visible|silent)$') { $present = $Matches[1] } elseif ($line -match '^CLASS_CODE=([0-9A-F]{8})$') { $presentCode = $Matches[1] } }
    if ($ClassCode -and -not $Mode) { $Mode = 'silent' }
    if (-not $Mode -and -not $NoQuestions) {
        $type = (Read-Host "How should the kiosk work on this PC? 1 = students sign in, 2 = silent, no sign-in (Enter keeps $(if ($present -eq 'silent') { 2 } else { 1 }))").Trim()
        $Mode = switch ($type) { '' { $present } '1' { 'visible' } '2' { 'silent' } default { Stop-Setup 'Type 1 or 2. Nothing was changed.' } }
    }
    $Mode = if ($Mode) { $Mode.ToLowerInvariant() } else { $present }
    if ($Mode -notin 'visible', 'silent') { Stop-Setup 'The mode is visible or silent. Nothing was changed.' }
    if ($Mode -eq 'silent') {
        if (-not $ClassCode -and -not $NoQuestions) { $ClassCode = Read-Host "Class code, 8 characters, for example 1A2B3C4D$(if ($presentCode) { ' (press Enter to keep the present one)' })" }
        $ClassCode = ($ClassCode -replace '[\s\p{Pd}]', '').ToUpperInvariant()
        if (-not $ClassCode) { $ClassCode = $presentCode }
        if ($ClassCode -notmatch '^[0-9A-F]{8}$') { Stop-Setup 'The class code has 8 characters, only 0 to 9 and A to F, for example 1A2B3C4D. Nothing was changed.' }
    }
    $old = "$data\supabase.local.properties"
    if ((Test-Path $old) -and -not (Test-Path "$data\workshop-kit.txt")) { Stop-Setup 'This PC already has kiosk settings that are not from this kit. Call Deepanjal.' }

    # The older kiosk kept its records in the accounts of the students. The service does not look there.
    if (Test-Path "$target\start.cmd") {
        $waiting = @(Get-CimInstance Win32_UserProfile -Filter 'Special = FALSE' | ForEach-Object { Get-ChildItem "$($_.LocalPath)\AppData\Local\LabControlStudentAgent\pending" -Recurse -File -Filter *.json -ErrorAction SilentlyContinue }).Count
        if ($waiting) {
            Write-Host "$waiting records of the older kiosk are not sent yet, and the new kiosk will not send them. To send them first: stop here, connect the internet, sign in to Windows as the student and wait 2 minutes." -ForegroundColor Yellow
            if (-not $NoQuestions -and (Read-Host 'To go on without sending them, type GO').Trim() -ne 'GO') { Stop-Setup 'Nothing was changed.' }
        }
    }

    Write-Host 'Copying the kiosk...'
    # A running kiosk is closed here. Pages not sent yet wait on the disk and are sent later.
    if (Get-ScheduledTask -TaskName WorkshopKioskWatch -ErrorAction SilentlyContinue) { Disable-ScheduledTask -TaskName WorkshopKioskWatch | Out-Null; Stop-ScheduledTask -TaskName WorkshopKioskWatch }
    if (Get-Service LabControlKiosk -ErrorAction SilentlyContinue) { Stop-Service LabControlKiosk -Force -ErrorAction SilentlyContinue; & sc.exe delete LabControlKiosk | Out-Null }
    Get-Process KioskService, LabControlStudentAgent, KioskSession -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$target\*" } | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 2
    # Windows keeps a deleted service as long as some program still looks at it.
    for ($i = 0; $i -lt 60 -and (Get-Service LabControlKiosk -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 500 }
    if (Get-Service LabControlKiosk -ErrorAction SilentlyContinue) { Stop-Setup 'The old service of the kiosk does not go away. Restart the PC, then run this file again.' }
    if (Test-Path $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    foreach ($folder in $target, $data, "$data\private") { if ((Get-Item -LiteralPath $folder -Force -ErrorAction SilentlyContinue).Attributes -band [IO.FileAttributes]::ReparsePoint) { Stop-Setup "$folder is a link to another place. Call Deepanjal." } }
    New-Item -ItemType Directory -Force $target, $data, "$data\private" | Out-Null
    Copy-Item "$kit\program\LabControlStudentAgent" $target -Recurse; Copy-Item "$kit\edge-extension" $target -Recurse; Copy-Item "$kit\scripts\watch.ps1" $target
    # A kit from a download carries a mark that makes Windows ask at every start. Only our own copy is cleaned.
    Get-ChildItem $target -Recurse -File | Unblock-File
    # Students may read and start the kiosk, only administrators may change it. In the data folder students see the names,
    # but every file there is closed to them, also the PC's own key, until it is opened below. The older kit let them read all.
    # Every account may make a folder in ProgramData. If a student made this one before, it must not stay theirs.
    & icacls.exe $data /setowner '*S-1-5-32-544' /T /C /Q | Out-Null; & icacls.exe "$data\*" /reset /T /C /Q 2>$null | Out-Null
    & icacls.exe $data /remove:g '*S-1-5-32-545' | Out-Null
    Set-Rights $target '*S-1-5-32-545:(OI)(CI)RX'; Set-Rights $data '*S-1-5-32-545:RX'; Set-Rights "$data\private"
    Set-Content "$data\workshop-kit.txt" 'Set up by the workshop kit. 9-REMOVE-AFTER-WORKSHOP.bat removes this folder.'
    Copy-Item -LiteralPath $settings $old -Force
    if (-not (Test-Path "$data\pairing-code.txt")) {
        $bytes = New-Object byte[] 32; $random = [Security.Cryptography.RandomNumberGenerator]::Create(); $random.GetBytes($bytes); $random.Dispose()
        Set-Content "$data\pairing-code.txt" ([Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')) -NoNewline
    }
    Set-Content "$target\copy-code.cmd" -Encoding ascii @'
@echo off
clip < "%ProgramData%\LabControlStudentAgent\pairing-code.txt"
echo The pairing code is copied. Paste it with Ctrl+V in the extension's options.
timeout /t 5
'@
    $shell = New-Object -ComObject WScript.Shell; $desktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
    function Add-Shortcut($name, $file) { $link = $shell.CreateShortcut("$desktop\$name.lnk"); $link.TargetPath = $file; $link.WorkingDirectory = $target; $link.Save() }
    Add-Shortcut 'Copy pairing code' "$target\copy-code.cmd"
    # Closed on this PC as long as the kiosk runs, also before a student signs in. Never put the browser of this PC here.
    $closed = if ($browser -eq 'Edge') { 'chrome.exe' } else { 'msedge.exe' }
    Set-Content "$data\always-blocked.txt" $closed, 'firefox.exe', 'brave.exe', 'opera.exe', 'vivaldi.exe', 'chromium.exe', 'arc.exe', 'ucbrowser.exe', 'duckduckgo.exe', 'waterfox.exe', 'librewolf.exe', 'maxthon.exe', 'avastbrowser.exe', 'avgbrowser.exe' -Encoding ascii
    Set-Content "$data\browser.txt" $browser -Encoding ascii
    # The rules of a class leave Chrome open here, or this PC would have no browser.
    if ($browser -eq 'Chrome') { Set-Content "$data\never-blocked.txt" 'chrome.exe' -Encoding ascii } else { Remove-Item "$data\never-blocked.txt" -ErrorAction SilentlyContinue }
    foreach ($name in 'pairing-code.txt', 'always-blocked.txt', 'never-blocked.txt', 'browser.txt', 'workshop-kit.txt') {
        if (Test-Path "$data\$name") { & icacls.exe "$data\$name" /grant '*S-1-5-32-545:R' | Out-Null; if ($LASTEXITCODE) { Stop-Setup "Could not set the access rights of $name." } }
    }
    # If the PC used the other browser until now, that one gets its old values back, as in remove.ps1.
    $keys = @{ Edge = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Chrome = 'HKLM:\SOFTWARE\Policies\Google\Chrome' }
    $policy = $keys[$other]; $before = "$data\$other-policies.txt"
    if (Test-Path $before) {
        foreach ($line in @(Get-Content $before)) {
            if ($line -notmatch '^(InPrivateModeAvailability|IncognitoModeAvailability|BrowserGuestModeEnabled|BrowserAddProfileEnabled|BrowserAddPersonEnabled)=(\d*)$' -or -not (Test-Path $policy)) { continue }
            if ($Matches[2]) { Set-ItemProperty $policy $Matches[1] ([int]$Matches[2]) -Type DWord } else { Remove-ItemProperty $policy $Matches[1] -ErrorAction SilentlyContinue }
        }
        Remove-Item $before
        Write-Host "This PC used $other until now. Add the extension in $browser too, step 3 on the guide." -ForegroundColor Yellow
    }
    # Windows without the extension: InPrivate or Incognito, guest and new profiles. The values from before are noted for the removal.
    $policy = $keys[$browser]; $before = "$data\$browser-policies.txt"
    if (-not (Test-Path $policy)) { New-Item $policy -Force | Out-Null }
    $wanted = if ($browser -eq 'Edge') { [ordered]@{ InPrivateModeAvailability = 1; BrowserGuestModeEnabled = 0; BrowserAddProfileEnabled = 0 } } else { [ordered]@{ IncognitoModeAvailability = 1; BrowserGuestModeEnabled = 0; BrowserAddPersonEnabled = 0 } }
    if (-not (Test-Path $before)) { Set-Content $before ($wanted.Keys | ForEach-Object { "$_=$((Get-ItemProperty $policy).$_)" }) -Encoding ascii }
    foreach ($name in $wanted.Keys) { Set-ItemProperty $policy $name $wanted[$name] -Type DWord }
    # The service does all the work, as SYSTEM. If it ends, Windows starts it again after 5 seconds, every time.
    # By hand only until the PC has its number: if the setup stops below, a new PC starts nothing by itself.
    New-Service -Name LabControlKiosk -DisplayName 'Lab Control Kiosk' -Description 'The kiosk of this lab PC.' -BinaryPathName "`"$target\LabControlStudentAgent\KioskService.exe`"" -StartupType Manual | Out-Null
    & sc.exe failure LabControlKiosk reset= 0 actions= restart/5000/restart/5000/restart/5000 | Out-Null; $bad = $LASTEXITCODE
    & sc.exe failureflag LabControlKiosk 1 | Out-Null; if ($bad -or $LASTEXITCODE) { Stop-Setup 'Windows did not take the settings of the service.' }
    # Starts the kiosk's part for the student at every sign-in of every account. Only an administrator can switch the task off.
    $task = @{
        TaskName  = 'WorkshopKiosk'
        Action    = New-ScheduledTaskAction -Execute "$target\LabControlStudentAgent\KioskSession.exe" -WorkingDirectory $target
        Trigger   = New-ScheduledTaskTrigger -AtLogOn
        Principal = New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545'
        Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances Parallel -ExecutionTimeLimit ([TimeSpan]::Zero)
    }
    Write-Host "Registering this PC as $Number..."
    $answer = Invoke-Kiosk --register $Number
    if (-not $answer.ok) { Stop-Setup "The kiosk is installed, but the PC has no number yet. $($answer.text)`nThen run this file again." }
    if ($Mode -eq 'silent') {
        $class = Invoke-Kiosk --check-class $ClassCode
        if (-not $class.ok) { Stop-Setup "The kiosk is installed, but the class code was not accepted. $($class.text)`nThen run this file again." }
    }
    # Only now, so that a PC with a wrong code stays in the mode it had.
    Set-Content "$data\mode.properties" $(if ($Mode -eq 'silent') { 'MODE=silent', "CLASS_CODE=$ClassCode" } else { 'MODE=visible' }) -Encoding ascii
    if ($Mode -eq 'visible') { Add-Shortcut 'Workshop kiosk' "$target\LabControlStudentAgent\KioskSession.exe" } else { Remove-Item "$desktop\Workshop kiosk.lnk" -ErrorAction SilentlyContinue }
    Register-ScheduledTask @task -Force | Out-Null
    Set-Service LabControlKiosk -StartupType Automatic; Start-Service LabControlKiosk
    # The watchdog. It runs as SYSTEM, so a student cannot end it. If it stops, Windows starts it again within a minute.
    $watch = @{
        TaskName  = 'WorkshopKioskWatch'
        Action    = New-ScheduledTaskAction -Execute "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$target\watch.ps1`""
        Trigger   = @((New-ScheduledTaskTrigger -AtStartup), (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 1)))
        Principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
        Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 65)
    }
    Register-ScheduledTask @watch -Force | Out-Null; Start-ScheduledTask -TaskName WorkshopKioskWatch
} catch { Stop-Setup "$($_.Exception.Message) Take a photo of this window and call Deepanjal." }
Write-Host "`nDONE. $($answer.text) School: $school." -ForegroundColor Green
Write-Host 'Check it on the dashboard, under "Registered computers".'
Write-Host "Date and time on this PC: $(Get-Date -Format 'dddd d MMMM yyyy, HH:mm'). Is it right?"
Write-Host "From now on the kiosk starts by itself and closes $other, Firefox and other browsers, for every account, until it is removed."
Write-Host 'If somebody ends the kiosk, it comes back within a minute. Task Manager is off for accounts without administrator rights.'
Write-Host "$browser opens no $(if ($browser -eq 'Edge') { 'InPrivate' } else { 'Incognito' }) and no guest windows until then."
Write-Host "Next: step 3 on the guide ($browser)."
if ($Mode -eq 'visible') { Write-Host 'Mode: students sign in. The kiosk shows its window after every sign-in to Windows.' }
else { Write-Host "Mode: silent. Nothing is seen on the screen. $($class.text)`nPages are recorded only while the teacher has that class open." }
exit 0
