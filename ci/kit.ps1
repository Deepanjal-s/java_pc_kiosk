# Tests the workshop kit's setup with made-up settings. No login; the class service is not reachable from here.
param($zip, $extension)
$ErrorActionPreference = 'Stop'; $script:failed = 0; $data = "$env:ProgramData\LabControlStudentAgent"; $exe = 'LabControlStudentAgent'
function Check($ok, $what, $detail = '') { if (-not $ok) { $script:failed++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' }) | $what | $detail" }
Add-Content "$env:WINDIR\System32\drivers\etc\hosts" "`n127.0.0.1 vlgrrsmjezjnoimmwash.supabase.co"
$kit = 'E:\'; if (-not (Test-Path $kit)) { $kit = 'C:\' }; $kit += 'USB stick\kit'; New-Item -ItemType Directory -Force "$kit\program", "$kit\settings", "$kit\scripts" | Out-Null
Expand-Archive (Resolve-Path $zip) 'C:\unz'; Copy-Item "C:\unz\$exe" "$kit\program" -Recurse; Copy-Item $extension "$kit\edge-extension" -Recurse; Copy-Item "$PSScriptRoot\kit\*.ps1" "$kit\scripts"
Get-ChildItem "$kit\program", "$kit\edge-extension" -Recurse -File | ForEach-Object { "$((Get-FileHash -LiteralPath $_.FullName).Hash.ToLower())  $($_.FullName.Substring($kit.Length + 1))" } | Set-Content "$kit\scripts\checksums.txt"
function Setup($name) { $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\setup.ps1" -NoQuestions -PcName $name 2>&1 | Out-String; [pscustomobject]@{ code = $LASTEXITCODE; text = $o } }
function Settings($name, $url, $password) { "SUPABASE_URL=$url`nSUPABASE_PUBLISHABLE_KEY=sb_publishable_madeup`nSUPABASE_KIOSK_EMAIL=a@example.com`nSUPABASE_KIOSK_PASSWORD=$password`nKIOSK_PC_NAME=$name" | Set-Content "$kit\settings\$name.properties" }
$dev = 'https://vlgrrsmjezjnoimmwash.supabase.co'
Settings 'T-LIVE' 'https://kvwjpzowmqhwlehrbxwx.supabase.co' 'made-up'; Settings 'T-EMPTY' $dev 'PLACEHOLDER-PASSWORD'; Settings 'T-01' $dev 'made-up-secret'
$r = Setup 'T-LIVE'; Check ($r.code -eq 1 -and $r.text -match 'not for the workshop database' -and -not (Test-Path C:\WorkshopKiosk)) 'live school settings are refused'
$r = Setup 'T-EMPTY'; Check ($r.code -eq 1 -and $r.text -match 'not finished') 'unfinished settings are refused'
$r = Setup 'T-99'; Check ($r.code -eq 1 -and $r.text -match 'no settings file') 'unknown PC is refused'
Add-Content "$kit\edge-extension\options.js" ' '; $r = Setup 'T-01'; Check ($r.code -eq 1 -and $r.text -match 'damaged') 'damaged stick is noticed'; Copy-Item "$extension\options.js" "$kit\edge-extension\options.js" -Force
$r = Setup 'T-01'; Check ($r.code -eq 0 -and $r.text -match 'DONE. This PC is T-01') 'setup works'; if ($r.code) { Write-Host $r.text }
$code = Get-Content "$data\pairing-code.txt" -Raw; Check ($code -match '^[A-Za-z0-9_-]{43}$') 'pairing code is made'; Check ($r.text -notmatch 'made-up-secret' -and -not $r.text.Contains($code)) 'no login or code on the screen'
$r = Setup 'T-01'; Check ($r.code -eq 0 -and (Get-Content "$data\pairing-code.txt" -Raw) -eq $code) 'second setup works and keeps the pairing code'
$desk = [Environment]::GetFolderPath('CommonDesktopDirectory'); Check ((Test-Path "$desk\Workshop kiosk.lnk") -and (Test-Path "$desk\Copy pairing code.lnk")) 'both shortcuts are on the desktop'

# A student account without administrator rights.
$pw = 'Aa1!' + [guid]::NewGuid().ToString('N').Substring(0, 12); $sec = ConvertTo-SecureString $pw -AsPlainText -Force; New-LocalUser student -Password $sec | Out-Null; Add-LocalGroupMember -SID S-1-5-32-545 -Member student
$cred = [pscredential]::new("$env:COMPUTERNAME\student", $sec); $share = 'C:\share'; New-Item -ItemType Directory $share | Out-Null; & icacls $share /grant '*S-1-5-32-545:(OI)(CI)F' | Out-Null
@'
$r = @{}; $d = "$env:ProgramData\LabControlStudentAgent"
foreach ($f in "$d\supabase.local.properties", "$d\pairing-code.txt", 'C:\WorkshopKiosk\start.cmd') { try { [IO.File]::AppendAllText($f, 'x'); $r["changed $f"] = $true } catch {} }
$r.reads = [bool](Get-Content "$d\supabase.local.properties"); $r | ConvertTo-Json | Set-Content C:\share\student.json
'@ | Set-Content "$share\s.ps1"
Start-Process powershell.exe -Credential $cred -WorkingDirectory $share -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File C:\share\s.ps1' -Wait; $s = Get-Content "$share\student.json" -Raw; Check ($s -match '"reads":\s*true' -and $s -notmatch 'changed') 'a student can use but not change the files' ($s -replace '\s+', ' ')
$shell = New-Object -ComObject WScript.Shell
Start-Process $shell.CreateShortcut("$desk\Workshop kiosk.lnk").TargetPath
$h = $null; for ($i = 0; $i -lt 60; $i++) { try { $h = Invoke-WebRequest 'http://127.0.0.1:48731/kiosk/policy' -Headers @{ Authorization = "Bearer $code" } -UseBasicParsing; break } catch { Start-Sleep -Milliseconds 500 } }
Check ($h.StatusCode -eq 200) 'the shortcut starts the kiosk and the extension can reach it' "$($h.Content)"
$bad = 0; try { Invoke-WebRequest 'http://127.0.0.1:48731/kiosk/policy' -Headers @{ Authorization = 'Bearer wrong' } -UseBasicParsing | Out-Null } catch { $bad = [int]$_.Exception.Response.StatusCode }; Check ($bad -eq 401) 'a wrong code is refused' $bad
$n = @(Get-Process $exe).Count; Start-Process $shell.CreateShortcut("$desk\Workshop kiosk.lnk").TargetPath; Start-Sleep 6; Check (@(Get-Process $exe).Count -eq $n) 'a second click does not start a second kiosk' "$n"
$r = Setup 'T-01'; Check ($r.code -eq 1 -and $r.text -match 'kiosk is running') 'setup says so while the kiosk runs'
Start-Process $shell.CreateShortcut("$desk\Copy pairing code.lnk").TargetPath; Start-Sleep 3; Check ("$(Get-Clipboard)".Trim() -eq $code) 'the second shortcut copies the pairing code'
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\scripts\remove.ps1" 2>&1 | Out-String; Check ($LASTEXITCODE -eq 0 -and -not (Test-Path C:\WorkshopKiosk) -and -not (Test-Path $data) -and -not (Test-Path "$desk\Workshop kiosk.lnk") -and -not (Get-Process $exe -ErrorAction SilentlyContinue)) 'remove takes everything away' $o.Trim()
New-Item -ItemType Directory $data | Out-Null; 'x' | Set-Content "$data\supabase.local.properties"; $r = Setup 'T-01'; Check ($r.code -eq 1 -and $r.text -match 'not from this kit') 'settings of another kiosk are not overwritten'
exit $script:failed
