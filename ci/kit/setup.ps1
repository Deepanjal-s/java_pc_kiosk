# Sets up one lab PC for the workshop. Run as administrator. Shows no login and no pairing code.
param([string]$PcName = $env:COMPUTERNAME, [switch]$NoQuestions)
$ErrorActionPreference = 'Stop'
$kit = Split-Path $PSScriptRoot; $target = 'C:\WorkshopKiosk'; $data = Join-Path $env:ProgramData 'LabControlStudentAgent'
function Stop-Setup($text) { Write-Host "`nSTOP: $text" -ForegroundColor Red; exit 1 }
try {
    foreach ($line in Get-Content "$kit\scripts\checksums.txt") {
        $sum, $file = $line -split '  ', 2
        if (-not (Test-Path -LiteralPath "$kit\$file") -or (Get-FileHash -LiteralPath "$kit\$file" -Algorithm SHA256).Hash -ne $sum) { Stop-Setup "A file on the USB stick is damaged or missing: $file. Copy the kit again." }
    }
    if (Get-ScheduledTask -TaskName LabControlStudentAgent -ErrorAction SilentlyContinue) { Stop-Setup 'Another kiosk is already installed on this PC. Call Deepanjal.' }
    if (Get-Process LabControlStudentAgent -ErrorAction SilentlyContinue) { Stop-Setup 'The kiosk is running. Close it first: right-click its icon near the clock, or restart the PC.' }

    $settings = "$kit\settings\$PcName.properties"
    if (-not (Test-Path -LiteralPath $settings)) {
        $names = @(Get-ChildItem "$kit\settings\*.properties" | ForEach-Object BaseName)
        if ($NoQuestions -or -not $names) { Stop-Setup "There is no settings file for this PC ($PcName)." }
        Write-Host "This PC is called $PcName. There is no settings file with this name."
        Write-Host "Files on the stick: $($names -join ', ')"
        $PcName = (Read-Host 'Type the name of the file for this PC. Use each name for one PC only').Trim()
        if ($names -notcontains $PcName) { Stop-Setup 'This name is not on the list.' }
        $settings = "$kit\settings\$PcName.properties"
    }
    $values = @{}; foreach ($line in Get-Content -LiteralPath $settings) { if ($line -match '^([A-Z_]+)=(.+)$') { $values[$Matches[1]] = $Matches[2].Trim() } }
    foreach ($name in 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY', 'SUPABASE_KIOSK_EMAIL', 'SUPABASE_KIOSK_PASSWORD', 'KIOSK_PC_NAME') { if (-not $values[$name] -or $values[$name] -like '*PLACEHOLDER*') { Stop-Setup "The settings file is not finished ($name)." } }
    if ($values.SUPABASE_URL -notmatch '^https://vlgrrsmjezjnoimmwash\.supabase\.co/?$') { Stop-Setup 'The settings file is not for the workshop database.' }
    $old = "$data\supabase.local.properties"
    if ((Test-Path $old) -and -not (Test-Path "$data\workshop-kit.txt")) { Stop-Setup 'This PC already has kiosk settings that are not from this kit. Call Deepanjal.' }

    Write-Host 'Copying the kiosk...'
    if (Test-Path $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    New-Item -ItemType Directory -Force $target, $data | Out-Null
    Copy-Item "$kit\program\LabControlStudentAgent" $target -Recurse; Copy-Item "$kit\edge-extension" $target -Recurse
    # Students may read and start the kiosk, only administrators may change it.
    foreach ($folder in $target, $data) { & icacls.exe $folder /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null; if ($LASTEXITCODE) { Stop-Setup "Could not set the access rights of $folder." } }
    Set-Content "$data\workshop-kit.txt" 'Set up by the workshop kit. 9-REMOVE-AFTER-WORKSHOP.bat removes this folder.'
    Copy-Item -LiteralPath $settings $old -Force
    if (-not (Test-Path "$data\pairing-code.txt")) {
        $bytes = New-Object byte[] 32; $random = [Security.Cryptography.RandomNumberGenerator]::Create(); $random.GetBytes($bytes); $random.Dispose()
        Set-Content "$data\pairing-code.txt" ([Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')) -NoNewline
    }
    Set-Content "$target\start.cmd" -Encoding ascii @'
@echo off
tasklist /FO CSV /NH /FI "IMAGENAME eq LabControlStudentAgent.exe" /FI "USERNAME eq %USERNAME%" | find /I "LabControlStudentAgent.exe" >nul && (echo The kiosk is already running. Look near the clock, under the small arrow. & timeout /t 8 & exit /b)
set /p KIOSK_BROWSER_TOKEN=<"%ProgramData%\LabControlStudentAgent\pairing-code.txt"
start "" /D "%USERPROFILE%" "C:\WorkshopKiosk\LabControlStudentAgent\LabControlStudentAgent.exe" --student
'@
    Set-Content "$target\copy-code.cmd" -Encoding ascii @'
@echo off
clip < "%ProgramData%\LabControlStudentAgent\pairing-code.txt"
echo The pairing code is copied. Paste it with Ctrl+V in the extension's options.
timeout /t 5
'@
    $shell = New-Object -ComObject WScript.Shell; $desktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
    foreach ($item in @('Workshop kiosk', 'start.cmd'), @('Copy pairing code', 'copy-code.cmd')) { $link = $shell.CreateShortcut("$desktop\$($item[0]).lnk"); $link.TargetPath = "$target\$($item[1])"; $link.WorkingDirectory = $target; $link.Save() }
} catch { Stop-Setup "$($_.Exception.Message) Take a photo of this window and call Deepanjal." }
Write-Host "`nDONE. This PC is $($values.KIOSK_PC_NAME)." -ForegroundColor Green
Write-Host "Date and time on this PC: $(Get-Date -Format 'dddd d MMMM yyyy, HH:mm'). Is it right?"
Write-Host 'Next: step 3 on the guide (Edge).'
exit 0
