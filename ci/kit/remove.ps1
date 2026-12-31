# Removes what setup.ps1 put on this PC. Run as administrator.
$ErrorActionPreference = 'Stop'; $target = 'C:\WorkshopKiosk'; $data = Join-Path $env:ProgramData 'LabControlStudentAgent'
try {
    # The watchdog first, or it would start the kiosk again.
    if (Get-ScheduledTask -TaskName WorkshopKioskWatch -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName WorkshopKioskWatch; Unregister-ScheduledTask -TaskName WorkshopKioskWatch -Confirm:$false; Start-Sleep 2 }
    if (Get-ScheduledTask -TaskName WorkshopKiosk -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName WorkshopKiosk -Confirm:$false }
    Get-Process LabControlStudentAgent -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$target\*" } | Stop-Process -Force; Start-Sleep 2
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
    $desktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
    foreach ($name in 'Workshop kiosk', 'Copy pairing code') { Remove-Item "$desktop\$name.lnk" -ErrorAction SilentlyContinue }
    if (Test-Path $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    if (Test-Path "$data\workshop-kit.txt") { Remove-Item -LiteralPath $data -Recurse -Force } elseif (Test-Path $data) { Write-Host "$data is not from this kit. It stays." }
} catch { Write-Host "STOP: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
Write-Host 'Removed. Now open Edge, Extensions, and remove "Lab Control Managed Websites" there.' -ForegroundColor Green
exit 0
