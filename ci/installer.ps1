# Installer checks on Windows. No login, nothing is sent anywhere.
param($zip)
$ErrorActionPreference = 'Stop'; $n = 'LabControlStudentAgent'; $script:failed = 0
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
$dir = "$env:ProgramFiles\$n"; $src = 'C:\kiosk zip test'; Expand-Archive (Resolve-Path $zip) $src
function Install { Push-Location C:\; $script:out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$src\scripts\install-windows-service.ps1" 2>&1 | Out-String); $script:code = $LASTEXITCODE; Pop-Location }
function Kiosk { @(Get-Process $n -ErrorAction SilentlyContinue) }
function Names($d) { @(Get-ChildItem $d -Recurse -File | ForEach-Object { $_.FullName.Substring($d.Length) } | Where-Object { $_ -ne '\policy.json' } | Sort-Object) }
$want = Names "$src\$n"
# the task as the old installer made it
schtasks /Create /TN $n /TR "C:\Program Files\$n\$n.exe" /SC ONLOGON /RL HIGHEST /F | Out-Null

$bat = (cmd /c "echo. | `"$src\Install-$n.bat`"" 2>&1 | Out-String)
Check ($bat -match 'SUCCESS: Lab Control Student Agent Installed') '#19 the .bat from the ZIP installs, folder with spaces'; if ($script:failed) { Write-Host $bat }
Check ((Compare-Object $want (Names $dir)).Count -eq 0) 'all program files are there' "$($want.Count) files"
Check ((Kiosk).Count -ge 1 -and (Kiosk)[0].Path -eq "$dir\$n.exe") 'kiosk runs'
$t = Get-ScheduledTask $n; $a = $t.Actions[0]
Check ($a.Execute -eq "$dir\$n.exe" -and -not $a.Arguments) '#20 task path is whole' $a.Execute
Check ($a.WorkingDirectory -eq $dir) '#20 start folder' $a.WorkingDirectory
Check ($t.Principal.GroupId -match 'Users' -and -not $t.Principal.UserId) '#20 runs for every account' "group $($t.Principal.GroupId)"
Check (-not $t.Triggers[0].UserId -and $t.Triggers[0].CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger') '#20 at sign-in of any account'
Check (-not $t.Settings.DisallowStartIfOnBatteries -and -not $t.Settings.StopIfGoingOnBatteries -and $t.Settings.ExecutionTimeLimit -eq 'PT0S' -and $t.Settings.MultipleInstances -eq 'Parallel') '#20 battery, no time limit, two accounts at once' "$($t.Settings.ExecutionTimeLimit) $($t.Settings.MultipleInstances)"
$r = (Get-ScheduledTaskInfo $n).LastTaskResult; Check ($t.State -eq 'Running' -or $r -eq 267009) '#20 the task itself started the kiosk' "state $($t.State), result $r"
$e = Start-Process msedge.exe -PassThru -ArgumentList '--no-first-run', 'about:blank'; Start-Sleep 9
Check (-not (Get-Process msedge -ErrorAction SilentlyContinue)) 'installed kiosk uses its policy.json: Edge closes'

'{"mode":"LOCKED","blockedApps":["msedge.exe","mspaint.exe"],"blockedSites":[]}' | Set-Content "$dir\policy.json"; $old = (Kiosk).Id; $h = (Get-FileHash "$dir\policy.json").Hash
Install; Check ($code -eq 0) '#21 installing again while it runs' "exit $code"; if ($code) { Write-Host $out }
Check ((Compare-Object $want (Names $dir)).Count -eq 0) '#21 all files are there, no leftovers'
Check ((Get-FileHash "$dir\policy.json").Hash -eq $h) '#21 policy.json is kept'
Check ((Kiosk).Count -ge 1 -and -not ((Kiosk).Id | Where-Object { $_ -in $old })) '#21 the new kiosk runs, the old one is gone'
Check (@(Get-ScheduledTask $n).Count -eq 1) '#21 one task'

$jar = Get-ChildItem "$dir\app\*.jar" | Select-Object -First 1; $lock = [IO.File]::Open($jar.FullName, 'Open', 'Read', 'Read')
Install; Check ($code -ne 0 -and $out -match 'old ones were put back') '#21 a locked file: fails with a clear message' "exit $code"; $lock.Dispose()
$diff = @(Compare-Object $want (Names $dir | Where-Object { $_ -notmatch '^\\update-' })); Check ($diff.Count -eq 0) '#21 a locked file: installation still whole' (($diff | Select-Object -First 6 | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" }) -join '; ')
for ($i = 0; $i -lt 20 -and -not (Kiosk); $i++) { Start-Sleep -Milliseconds 500 }; Check ((Kiosk).Count -ge 1) '#21 a locked file: old kiosk runs again'

(Kiosk) | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 2; Remove-Item -Recurse -Force "$dir\runtime", "$dir\$n.exe"
Install; Check ($code -eq 0 -and (Compare-Object $want (Names $dir)).Count -eq 0) '#21 repairs a broken installation' "exit $code"
$un = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$src\scripts\uninstall-windows.ps1" 2>&1 | Out-String); Start-Sleep 1
Check (-not (Test-Path $dir) -and -not (Get-ScheduledTask $n -ErrorAction SilentlyContinue) -and -not (Kiosk)) 'the uninstaller still removes everything'

# the repo layout after a build
New-Item -ItemType Directory -Force C:\repo\dist\windows | Out-Null; Copy-Item "$src\scripts" C:\repo -Recurse; Copy-Item "$src\$n" C:\repo\dist\windows -Recurse
Push-Location C:\repo; & powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\install-windows-service.ps1 | Out-Null; Check ($LASTEXITCODE -eq 0 -and (Test-Path "$dir\$n.exe")) 'install from the repository after a build'; & powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\uninstall-windows.ps1 | Out-Null; Pop-Location

# an account without administrator rights
$pw = [guid]::NewGuid().ToString() + 'aA1!'; $sec = ConvertTo-SecureString $pw -AsPlainText -Force; New-LocalUser kstudent -Password $sec | Out-Null; Add-LocalGroupMember -SID S-1-5-32-545 -Member kstudent
$cred = [pscredential]::new("$env:COMPUTERNAME\kstudent", $sec); New-Item -ItemType Directory C:\kout | Out-Null; icacls C:\kout /grant 'kstudent:(OI)(CI)M' | Out-Null
@"
`$u = (Get-CimInstance Win32_UserProfile | Where-Object SID -eq ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)).LocalPath; if (-not `$u) { `$u = 'C:\Users\kstudent' }; `$env:USERPROFILE = `$u; `$env:LOCALAPPDATA = "`$u\AppData\Local"; `$env:APPDATA = "`$u\AppData\Roaming"; `$env:TEMP = "`$env:LOCALAPPDATA\Temp"; `$env:TMP = `$env:TEMP
`$d = "`$env:LOCALAPPDATA\$n"; New-Item -ItemType Directory -Force "`$d\pending" | Out-Null; 'x' | Set-Content "`$d\pending\event.json"
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File '$src\scripts\install-windows-service.ps1' *> C:\kout\log.txt
"exit `$LASTEXITCODE; pending `$(Test-Path "`$d\pending\event.json"); exe `$(Test-Path "`$d\$n.exe"); running `$([bool](Get-Process $n -ErrorAction SilentlyContinue)); vbs `$(Test-Path "`$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\$n.vbs")" | Set-Content C:\kout\r.txt
"@ | Set-Content C:\kout\run.ps1
$p = Start-Process powershell.exe -Credential $cred -LoadUserProfile -WorkingDirectory C:\kout -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'C:\kout\run.ps1' -PassThru -WindowStyle Hidden; [void]$p.WaitForExit(90000)
$r = if (Test-Path C:\kout\r.txt) { (Get-Content C:\kout\r.txt -Raw).Trim() } else { 'no answer' }
Check ($r -eq 'exit 0; pending True; exe True; running True; vbs True') 'account without administrator rights: own copy, unsent logs kept' $r; if ($r -notmatch 'exit 0') { Get-Content C:\kout\log.txt -ErrorAction SilentlyContinue } # shown only on failure
# later an administrator installs for all accounts
$vbs = 'C:\Users\kstudent\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup\LabControlStudentAgent.vbs'; $own = 'C:\Users\kstudent\AppData\Local\LabControlStudentAgent'
$had = Test-Path $vbs; Install; Check ($code -eq 0 -and $had -and -not (Test-Path $vbs)) 'install for all accounts removes the older start file of one account' "exit $code, was there $had"
Check (Test-Path "$own\pending\event.json") 'its unsent logs stay'
Check (@(Kiosk | Where-Object Path -ne "$dir\$n.exe").Count -eq 0 -and (Kiosk).Count -ge 1) 'only the new kiosk runs'
Check ($out -match 'Blocked by policy.json: msedge.exe') 'the message names what is blocked'
'{ broken' | Set-Content "$dir\policy.json"; Install; Check ($code -eq 0 -and $out -match 'cannot be read') 'a broken policy.json is reported, the installation is fine' "exit $code"
Remove-Item C:\kout\r.txt, C:\kout\log.txt; $p = Start-Process powershell.exe -Credential $cred -LoadUserProfile -WorkingDirectory C:\kout -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'C:\kout\run.ps1' -PassThru -WindowStyle Hidden; [void]$p.WaitForExit(60000)
Check ((Get-Content C:\kout\r.txt -Raw) -match '^exit 1' -and (Get-Content C:\kout\log.txt -Raw) -match 'already installed for all' -and -not (Test-Path $vbs)) 'a student cannot add a second kiosk next to it' "$(Get-Content C:\kout\r.txt)"
exit $script:failed
