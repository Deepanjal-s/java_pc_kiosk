# Kiosk test on a real Windows PC, 30 Dec 2026

Windows 11 Pro 26H2, screen 1366 x 768, build of PR #17 (`4d341b2`), a dev database and a made-up student. The student account had no administrator rights. Full results: [RESULTS.md](https://github.com/Deepanjal-s/java_pc_kiosk/blob/windows-real-pc-results/windows-results/RESULTS.md) on the fork branch `windows-real-pc-results`.

## Result

**50 checks: 43 passed, 6 failed, 1 partly tested.** java_pc_kiosk #14 to #17 and web_supabase_kiosk_moderator #9 were merged into `develop` the same day.

| Part | Passed | Failed | Partly |
|---|---|---|---|
| 1. Preparation (1.1 to 1.6) | 6 | 0 | 0 |
| 3. Student account, class mode (3.1 to 3.8) | 8 | 0 | 0 |
| 4. PRs #14 to #17 (4.1 to 4.17) | 15 | 2 (4.5, 4.17) | 0 |
| 5. Edge and websites (5.1 to 5.8) | 8 | 0 | 0 |
| 6. Installer (6.1 to 6.11) | 6 | 4 (6.1, 6.3, 6.6, 6.9) | 1 (6.7) |

## The 6 failures have 4 causes

| Check | Failure | Issue |
|---|---|---|
| 4.5, 4.17 | Calculator is never logged as opened, no time in front | [#18](https://github.com/Pragament/java_pc_kiosk/issues/18) |
| 6.1 | Installing from the ZIP fails | [#19](https://github.com/Pragament/java_pc_kiosk/issues/19) |
| 6.3, 6.6 | The start task has a wrong path, no kiosk after a restart | [#20](https://github.com/Pragament/java_pc_kiosk/issues/20) |
| 6.9 | Installing again while the kiosk runs breaks the installation | [#21](https://github.com/Pragament/java_pc_kiosk/issues/21) |

## How to repeat them

- **4.5 and 4.17:** join a class, allow `calculatorapp.exe`, keep Calculator in front for 20 seconds, look at the log. No OPENED row. Blocking it works. The window belongs to `ApplicationFrameHost.exe`.
- **6.1:** unpack the ZIP, run `Install-LabControlStudentAgent.bat` as administrator. "Source package directory not found". Way around it: put `LabControlStudentAgent` into `dist\windows\` next to `scripts` and run `install-windows-service.ps1` from there.
- **6.3:** install, then `schtasks /Query /TN LabControlStudentAgent /V /FO LIST`. The task runs `C:\Program`; last result -2147024894 (file not found).
- **6.6:** restart after installing and sign in. No kiosk runs, Edge stays open. In our run `labadmin` was signed in too, so "student only" is still to be tried.
- **6.9:** with the kiosk running, install again. Exit code 1, 14 of 257 files left, `policy.json` gone.

**What the partial test 6.7 still needs:** changing `policy.json` and deleting the folder were refused for the student. Ending the installed kiosk as the student was not tried, because it did not run after the restart. It needs the fix for #20 first; then sign in as `student` only, end the kiosk in Task Manager, and write down whether Windows refuses.

## Seen, but no failed check and no issue yet

1. A second kiosk can be started while one is running in the same account.
2. Windows 11 hides the tray icon after X, and the kiosk gives no hint. The tester started a second kiosk twice because of it.
3. The uninstaller tells a student "Completed Cleanly" although it removed nothing, and deletes that student's folder for logs not sent yet.
4. The uninstaller leaves `C:\ProgramData\LabControlStudentAgent` with the kiosk login on the PC.

**Still needs a real PC:** 6.6 with only the student signed in, 6.7, running on battery, which `policy.json` a working start task uses, other Store apps, real Word and Excel, two PCs at once.
