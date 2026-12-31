# Removes what setup.ps1 put on this PC. Run as administrator.
$ErrorActionPreference = 'Stop'; $target = 'C:\WorkshopKiosk'; $data = Join-Path $env:ProgramData 'LabControlStudentAgent'
try {
    if (Get-ScheduledTask -TaskName WorkshopKiosk -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName WorkshopKiosk -Confirm:$false }
    Get-Process LabControlStudentAgent -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$target\*" } | Stop-Process -Force; Start-Sleep 2
    $desktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
    foreach ($name in 'Workshop kiosk', 'Copy pairing code') { Remove-Item "$desktop\$name.lnk" -ErrorAction SilentlyContinue }
    if (Test-Path $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    if (Test-Path "$data\workshop-kit.txt") { Remove-Item -LiteralPath $data -Recurse -Force } elseif (Test-Path $data) { Write-Host "$data is not from this kit. It stays." }
} catch { Write-Host "STOP: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
Write-Host 'Removed. Now open Edge, Extensions, and remove "Lab Control Managed Websites" there.' -ForegroundColor Green
exit 0
