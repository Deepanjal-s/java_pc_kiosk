# Runs as SYSTEM, started by the task WorkshopKioskWatch. Makes no calls to the server.
# Every 10 seconds: starts the service of the kiosk if it was stopped. For each signed-in account: starts
# the kiosk's part for the student again if it was ended, also in silent mode, and keeps Task Manager off
# if the account has no administrator rights. 9-REMOVE-AFTER-WORKSHOP.bat undoes all of it.
$Data = Join-Path $env:ProgramData 'LabControlStudentAgent'; $ErrorActionPreference = 'Stop'; $list = "$Data\task-manager-off.txt"; $missing = @{}; $seen = @{}
Add-Type -Namespace Kiosk -Name Native -MemberDefinition @'
[DllImport("wtsapi32.dll", SetLastError = true)] public static extern bool WTSQueryUserToken(uint session, out IntPtr token);
[DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr handle);
'@
function Get-Account($session) {
    $token = [IntPtr]::Zero
    if (-not [Kiosk.Native]::WTSQueryUserToken($session, [ref]$token)) { return }
    try {
        $id = New-Object Security.Principal.WindowsIdentity $token
        # An administrator's everyday token lists the group as "deny only", so all claims are checked.
        [pscustomobject]@{ Sid = $id.User.Value; Admin = @($id.Claims | Where-Object { $_.Value -eq 'S-1-5-32-544' }).Count -gt 0 }
        $id.Dispose()
    } finally { [Kiosk.Native]::CloseHandle($token) | Out-Null }
}
function Hide-TaskManager($sid) {
    $root = "Registry::HKEY_USERS\$sid"; $key = "$root\Software\Microsoft\Windows\CurrentVersion\Policies\System"
    if (-not (Test-Path $root)) { return }
    if ((Get-ItemProperty $key -ErrorAction SilentlyContinue).DisableTaskMgr -eq 1) { return }
    # Noted first, so that the removal always knows about it.
    if (@(Get-Content $list -ErrorAction SilentlyContinue) -notcontains $sid) { Add-Content $list $sid -Encoding ascii }
    if (-not (Test-Path $key)) { New-Item $key -Force | Out-Null }
    Set-ItemProperty $key DisableTaskMgr 1 -Type DWord
}
# After an hour it ends, and Windows starts a fresh one within a minute.
$service = New-Object -ComObject Schedule.Service; $service.Connect(); $end = [DateTime]::UtcNow.AddHours(1)
while ([DateTime]::UtcNow -lt $end) {
    try {
        if ($end -gt [DateTime]::UtcNow.AddHours(1)) { break }   # the clock was set back
        try { if ((Get-Service LabControlKiosk).Status -eq 'Stopped') { Start-Service LabControlKiosk } } catch { Set-Content 'C:\WorkshopKiosk\watch.log' "$([DateTime]::UtcNow) $_" }
        $all = @(Get-Process); $now = [DateTime]::UtcNow
        $running = @($all | Where-Object { $_.ProcessName -eq 'KioskSession' -and $_.Path -like 'C:\WorkshopKiosk\*' } | ForEach-Object { $_.SessionId })
        foreach ($session in $all | ForEach-Object { $_.SessionId } | Where-Object { $_ -gt 0 } | Sort-Object -Unique) {
            $account = Get-Account $session
            if (-not $account) { $missing.Remove($session); $seen.Remove($session); continue }
            if (-not $account.Admin) { try { Hide-TaskManager $account.Sid } catch { Set-Content 'C:\WorkshopKiosk\watch.log' "$now $_" } }
            if ($running -contains $session) { $seen[$session] = $true; $missing.Remove($session); continue }
            if (-not $missing.ContainsKey($session)) { $missing[$session] = $now; continue }
            # Right after the sign-in the normal start gets time first.
            $wait = if ($seen[$session]) { 9 } else { 40 }
            if (($now - $missing[$session]).TotalSeconds -lt $wait) { continue }
            $missing[$session] = $now
            $service.GetFolder('\').GetTask('WorkshopKiosk').RunEx($null, 4, $session, $null) | Out-Null   # 4: in this session
        }
    } catch { Set-Content 'C:\WorkshopKiosk\watch.log' "$([DateTime]::UtcNow) $_" -ErrorAction SilentlyContinue }
    Start-Sleep 10
}
