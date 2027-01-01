# Removes what setup.ps1 put on this PC. Run as administrator.
param([switch]$NoQuestions)
$ErrorActionPreference = 'Stop'; $target = 'C:\WorkshopKiosk'; $data = Join-Path $env:ProgramData 'LabControlStudentAgent'
try {
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Right-click 9-REMOVE-AFTER-WORKSHOP.bat and choose "Run as administrator".' }
    # Records wait on the disk and are sent by the kiosk. After the removal nobody sends them. The older kiosk kept them in the accounts of the students.
    $waiting = @(Get-ChildItem "$data\private\pending" -Recurse -File -Filter *.json -ErrorAction SilentlyContinue).Count
    $older = @(Get-CimInstance Win32_UserProfile -Filter 'Special = FALSE' | ForEach-Object { Get-ChildItem "$($_.LocalPath)\AppData\Local\LabControlStudentAgent\pending" -Recurse -File -Filter *.json -ErrorAction SilentlyContinue }).Count
    if ($waiting) { Write-Host "$waiting records of this PC are not sent yet. Connect the internet, wait 2 minutes and run this file again." -ForegroundColor Yellow }
    if ($older) { Write-Host "$older records of an older kiosk wait in the accounts of students. Only the older kiosk can send them." -ForegroundColor Yellow }
    if (($waiting -or $older) -and -not $NoQuestions -and (Read-Host 'To remove the kiosk without sending them, type REMOVE').Trim() -ne 'REMOVE') { Write-Host 'Nothing was removed.'; exit 1 }
    # The watchdog first, or it would start the kiosk again. Then the service, and last what runs for the students.
    if (Get-ScheduledTask -TaskName WorkshopKioskWatch -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName WorkshopKioskWatch; Unregister-ScheduledTask -TaskName WorkshopKioskWatch -Confirm:$false; Start-Sleep 2 }
    if (Get-ScheduledTask -TaskName WorkshopKiosk -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName WorkshopKiosk -Confirm:$false }
    if (Get-Service LabControlKiosk -ErrorAction SilentlyContinue) { Stop-Service LabControlKiosk -Force -ErrorAction SilentlyContinue; & sc.exe delete LabControlKiosk | Out-Null }
    Get-Process KioskService, LabControlStudentAgent, KioskSession -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$target\*" } | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 2
    for ($i = 0; $i -lt 60 -and (Get-Service LabControlKiosk -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 500 }
    if (Get-Service LabControlKiosk -ErrorAction SilentlyContinue) { throw 'The service of the kiosk does not go away. Restart the PC and run this file again.' }
    # Task Manager back on, only for the accounts where the kiosk switched it off.
    foreach ($sid in @(Get-Content "$data\task-manager-off.txt" -ErrorAction SilentlyContinue | Where-Object { $_ -match '^S-1-5-21-[0-9-]+$|^S-1-12-1-[0-9-]+$' })) {
        $hive = $sid; $loaded = $false
        if (-not (Test-Path "Registry::HKEY_USERS\$sid")) {
            $folder = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" -ErrorAction SilentlyContinue).ProfileImagePath
            if (-not $folder -or -not (Test-Path -LiteralPath "$folder\NTUSER.DAT")) { continue }   # the account is gone
            $hive = 'WorkshopKioskUndo'; & reg.exe load "HKU\$hive" "$folder\NTUSER.DAT" *> $null
            if ($LASTEXITCODE) { throw "Task Manager could not be turned on again for $folder. Restart the PC and run this file again." }
            $loaded = $true
        }
        $key = "HKU\$hive\Software\Microsoft\Windows\CurrentVersion\Policies\System"
        & reg.exe query $key /v DisableTaskMgr *> $null; $there = $LASTEXITCODE -eq 0; $undone = $true
        if ($there) { & reg.exe delete $key /v DisableTaskMgr /f *> $null; $undone = $LASTEXITCODE -eq 0 }
        if ($loaded) { & reg.exe unload "HKU\$hive" *> $null }
        if (-not $undone) { throw "Task Manager could not be turned on again for account $sid." }
    }
    # The browser of this PC gets back the values from before the setup.
    $keys = @{ Edge = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Chrome = 'HKLM:\SOFTWARE\Policies\Google\Chrome' }
    foreach ($name in 'Edge', 'Chrome') {
        $policy = $keys[$name]
        foreach ($line in @(Get-Content "$data\$name-policies.txt" -ErrorAction SilentlyContinue)) {
            if ($line -notmatch '^(InPrivateModeAvailability|IncognitoModeAvailability|BrowserGuestModeEnabled|BrowserAddProfileEnabled|BrowserAddPersonEnabled)=(\d*)$' -or -not (Test-Path $policy)) { continue }
            if ($Matches[2]) { Set-ItemProperty $policy $Matches[1] ([int]$Matches[2]) -Type DWord } else { Remove-ItemProperty $policy $Matches[1] -ErrorAction SilentlyContinue }
        }
    }
    $browser = if ((Get-Content "$data\browser.txt" -ErrorAction SilentlyContinue) -eq 'Chrome') { 'Chrome' } else { 'Edge' }
    $desktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
    foreach ($name in 'Workshop kiosk', 'Copy pairing code') { Remove-Item "$desktop\$name.lnk" -ErrorAction SilentlyContinue }
    if (Test-Path $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    if (Test-Path "$data\workshop-kit.txt") { Remove-Item -LiteralPath $data -Recurse -Force } elseif (Test-Path $data) { Write-Host "$data is not from this kit. It stays." }
} catch { Write-Host "STOP: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
Write-Host "Removed. Now open $browser, Extensions, and remove `"Lab Control Managed Websites`" there." -ForegroundColor Green
exit 0
