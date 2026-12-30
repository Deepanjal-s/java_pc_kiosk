# Results: kiosk on a real Windows PC

Public file: no login, key, join code, e-mail address or real name.

- Build: PR #17, commit 4d341b2
- Windows version: Windows 11 Pro 26H2, build 26300.10253. Screen 1366 x 768, scaling about 100%
- Real Office installed: No Word or Excel program found (only an "Updates" folder and the Microsoft 365 hub app)
- Start time / end time: 2026-12-30 16:00 / 19:15 (+05:30)
- PC clock: it was exactly 5 h 30 min behind real time at the start (it showed 10:30). Found at 16:38, after the class was started and before the student joined.
- Class started 2026-12-30 16:38 (+05:30), set to block list (policy version 1) before the student joined
- Class ended 2026-12-30 18:46 (+05:30)

| # | Result (Passed / Failed / Not tested) | What we saw |
|---|---|---|
| 1.1 Restore point "Before kiosk test" exists | Passed | Verified restore point number 1 before creating either account. |
| 1.2 `student` is not an administrator | Passed | Confirmed membership in Users and checked that the account is absent from Administrators. Checked again at the start of the test: same. |
| 1.3 Settings file names `vlgrrsmjezjnoimmwash` and not `kvwjpzow | Passed | Verified the test project reference and excluded the live project. The installed settings matched the checked file. (Earlier check. Checked again at the start of the test in an administrator window: only the test project is named. SYSTEM and Administrators have full control, `student` can only read, a normal labadmin window is refused.) |
| 1.4 Files in `build` match `SHA256SUMS.txt` | Passed | All 6 listed files match. |
| 1.5 Write down the Windows version, screen scaling, and the star | Passed | Written down above. |
| 1.6 Is the real Word or Excel installed? | Passed | No WINWORD.EXE or EXCEL.EXE in the Office folder, no Office install registered. |
| 3.1 Look at the window | Passed | All fields and the button are readable. A black console window also opens together with the kiosk. |
| 3.2 Join with a wrong code | Passed | Refused. The message said, in the user's words, that the class is not there. Exact text not written down. |
| 3.3 Join: join code, roll number `TEST-001`, name `Asha Example` | Passed | Message: class is active, monitoring and restrictions are running. |
| 3.4 Dashboard | Passed | Dashboard at 16:56: LAB-PC-01, TEST-001, Online, APPLIED v1. (Started with a desktop shortcut with the same --student option, not with Win+R.) |
| 3.5 Close the window with X | Passed | X hides the window and the kiosk stays Online. Notepad (blocked) was still closed while it was hidden. A double click on the tray icon brings the window back. Windows 11 hid the icon: it had to be turned on in Settings, Taskbar, Other system tray icons. |
| 3.6 Turn Wi-Fi off for 1 minute, open Notepad, turn Wi-Fi on | Passed | Notepad opened at 17:41 with Wi-Fi off. Rows arrived at 17:43:00, after Wi-Fi was back, with the original times. Notepad was in front twice (17:41:00 for 8 s, 17:41:17 for 58 s) and each arrived once, no doubles. The dashboard shows two lines per opening: one with the time in front and one with 'Unavailable'. |
| 3.7 As `student`, try to open the settings file in `C:\ProgramDa | Passed | Yes, the student account can read the settings file, which holds the kiosk login. Checked with a command that only says yes or no; the file was not shown. |
| 3.8 End the kiosk in Task Manager | Passed | After End task no kiosk was left and Notepad stayed open although blocked (known, #10). Dashboard: last seen 17:04:00, Offline when checked at 17:07. Started and joined again: class active, Online, APPLIED v2 at 17:11. The dashboard now lists the student twice, once Online and once Offline. |
| 4.1 Block `notepad.exe` | Passed | Notepad blocked at 17:02. Dashboard: Pending v1, then APPLIED v2 within about 20 seconds. |
| 4.2 Block `code.exe` | Passed | FAILED v4 after about 16 seconds (known, #9). |
| 4.3 Allow `code.exe` again | Passed | APPLIED v5 after about 16 seconds. |
| 4.4 Notepad | Passed | Open one closed about 5 s after the block; opened again: closed after 1.6 s; allowed: stayed open 36 s until the user closed it. OPENED and BLOCKED are in the log. |
| 4.5 Calculator | Failed | Blocking works: open one closed about 5 s after the block, opened again: closed after 2.0 s, allowed: stayed open. BLOCKED is in the log, but OPENED never is (see 4.17). |
| 4.6 Paint | Passed | Open one closed about 5 s after the block; opened again: closed after 1.6 s; allowed: stayed open more than 6 minutes. OPENED and BLOCKED are in the log. |
| 4.7 Word stand-in, `C:\pragament-work\stand-ins\WINWORD.EXE` | Passed | Open one closed about 5 s after the block; opened again: closed after 2.0 s; allowed: stayed open. OPENED and BLOCKED are in the log as 'Microsoft Word'. |
| 4.8 Excel stand-in, `C:\pragament-work\stand-ins\EXCEL.EXE` | Passed | Open one closed about 4 s after the block; opened again: closed after 0.6 s; allowed: stayed open more than 5 minutes. OPENED and BLOCKED are in the log as 'Microsoft Excel'. |
| 4.9 While Word is blocked, the Excel stand-in is open | Passed | Word stand-in closed, Excel stand-in stayed open. |
| 4.10 Notepad open in `labadmin` while `notepad.exe` is blocked | Passed | Notepad closed in student at 17:50:30. Notepad in labadmin stayed open, also one that was open since 10:35 (before the clock was corrected). |
| 4.11 App mode **allow list**, allow only `winword.exe`. Open both | Passed | APPLIED v18. Word stayed open, Excel closed after 1.6 s, Edge (no rule of its own) closed within about 1 s each time it started. Notepad, Calculator, Paint and Firefox still had their own allow rules, and Excel its own block rule. Set back to block list afterwards. |
| 4.12 Block `gedit` | Passed | APPLIED v6. Nothing closed (Notepad, Calculator, Paint and both stand-ins stayed open). |
| 4.13 Block `gedit` and `notepad.exe` together | Passed | Both blocked: Notepad closed, status APPLIED v10 (Calculator, Paint and Word were blocked at the same time). |
| 4.14 Word stand-in in front for 30 s, then Excel stand-in for 20  | Passed | Compared with a small timer script in the student account. Word: timer 36.7 s, kiosk 35 s. Excel: timer 34.5 s, kiosk 35 s. |
| 4.15 Notepad 20 s in front, minimise it for 20 s, 20 s in front a | Passed | Separate times, not one long one. Notepad: timer 33.1 s, kiosk 33 s; then 59 s not in front; then timer 75.9 s, kiosk 76 s. |
| 4.16 Notepad 20 s in front, then Win+L for 30 s | Passed | Notepad in front, then Win+L at 18:14:18 for about 2.5 minutes. The kiosk logged 76 s, up to the lock, and a new time after signing in. The locked time was not counted. Kiosk and Notepad were still running. |
| 4.17 Calculator 20 s in front | Failed | Calculator was in front for about 124 s (18:17:37 to 18:19:41). The kiosk logged nothing. For Windows the window in front belongs to ApplicationFrameHost, not to CalculatorApp. |
| 5.1 Edge allowed, open it | Passed | Edge stayed open for more than 30 seconds. |
| 5.2 Block `msedge.exe` | Passed | The open Edge closed about 7 s after the block. Opened again at 18:26 and at 18:29: closed within about 1 s both times. |
| 5.3 Edge blocked, not opened by anyone, wait 2 minutes | Passed | No. In 3 minutes (18:26:33 to 18:29:41) Edge never started by itself, and there were no extra rows. In total 3 BLOCKED rows: one for the block itself and one for each of the two times the user opened Edge. |
| 5.4 Allow it again | Passed | Allowed again at 18:30. Edge opened and stayed open. |
| 5.5 Open `example.org` | Passed | example.org opened in the paired Edge and is in the log as OPENED at 18:40. The Edge start page is logged too, as ntp.msn.com. |
| 5.6 Block `example.org`, wait 45 seconds, open it | Passed | Blocked at 18:40:54. In the log as BLOCKED at 18:41:26. Edge shows: 'example.org is blocked. This page has been blocked by an extension. Try disabling your extensions. ERR_BLOCKED_BY_CLIENT'. example.com still opened. |
| 5.7 Unblock it, wait 45 seconds | Passed | Unblocked at 18:44:37. example.org opened again in Edge at about 18:46. |
| 5.8 End the class in the dashboard | Passed | Edge, Notepad and example.org were blocked, then the class was ended at 18:46:50. At about 18:48 all three worked again. The kiosk window says 'No active class' (it does not say that the class has just ended). |
| 6.1 In `C:\pragament-work\zip`, right-click `Install-LabControlS | Failed | Exact message: 'Source package directory not found (dist\windows\LabControlStudentAgent). Run scripts\build-windows-installer.ps1 first.' and 'Installation failed with exit code 1'. Nothing was installed: no program folder, no start task, no kiosk running. |
| 6.2 Only if 6.1 failed: make `C:\pragament-work\installer`, copy | Passed | Installed to C:\Program Files\LabControlStudentAgent, message 'Installation Completed Successfully!'. One kiosk runs in labadmin. It was not started by the task but by the installer's own second try, see 6.3. |
| 6.3 `schtasks /Query /TN LabControlStudentAgent /V /FO LIST` | Failed | Run As User: labadmin. Start In: N/A. Trigger: At logon time. The task cannot start the kiosk: its command is 'C:\Program' with the argument 'Files\LabControlStudentAgent\LabControlStudentAgent.exe', and Last Result is -2147024894 (file not found). Also set: Interactive only, No Start On Batteries, Stop On Battery Mode, stop after 72 hours. |
| 6.4 Open Edge in `labadmin` | Passed | Edge in labadmin closed by itself (known, #11). |
| 6.5 Which `policy.json` is used? Look in `C:\Program Files\LabCo | Passed | Only the installed policy.json (LOCKED, blocks msedge.exe) exists. None in System32. But this kiosk was started by the installer with the right start folder, not by the task. The task has no start folder and the kiosk looks for policy.json in the folder it is started from, so this could be different once the task works. Not tested. |
| 6.6 Restart the PC, sign in as `student` only | Failed | After the restart (19:04:46) no kiosk ran in student, and Edge stayed open. The user saw a window open and close by itself, but no kiosk was running at 19:07. The start task ran at 19:05:13 and failed again with 'file not found' (see 6.3). labadmin was also signed in at 19:05, so it was not 'student only', but no kiosk was running in any account. |
| 6.7 As `student`: end the kiosk, change the installed `policy.js | Not tested | Partly tested. As student, changing the installed policy.json was refused ('Access is denied') and deleting the folder was refused (258 files before and after). Ending the kiosk could not be tried, because it was not running after the restart (6.6). |
| 6.8 As `student`: run the uninstaller | Passed | The kiosk is still installed: 258 files, and the start task is still there. But the uninstaller does not say it was refused, see new problems. |
| 6.9 As `labadmin`: install a second time | Failed | First install again, with no kiosk running: worked, one kiosk running, one task. Second install, with the kiosk running: failed with exit code 1, 'Copy-Item: The process cannot access the file ... LabControlStudentAgent.exe because it is being used by another process'. After that only 14 of 257 program files were left and policy.json was gone. The old kiosk was still running, and there was one task. |
| 6.10 Uninstall as administrator | Passed | Task deleted, running kiosk ended, C:\Program Files\LabControlStudentAgent gone, exit code 0. (It was the broken installation from 6.9.) |
| 6.11 What is left? `C:\ProgramData\LabControlStudentAgent`, a `po | Passed | Left behind: only C:\ProgramData\LabControlStudentAgent, the folder of the settings file with the kiosk login. Not left: policy.json in System32, a Startup file, the start task, and the kiosk's data folder in labadmin (the uninstaller deletes that one too). |

## New problems found
(What was done, what was expected, what happened. Known ones #8 to #12 are not repeated.)
- A second kiosk can be started while one is already running in the same account. Done: started the program again at 17:00 while the first was in a class. Expected: the running window comes back, or a message. Happened: a second window with an empty join form opened, and both programs kept running.
- After X the kiosk is hard to find again on Windows 11. Done: closed the window with X. Expected: the student sees where it went. Happened: Windows 11 hides the new tray icon, the kiosk gives no hint, and the user started a second kiosk twice instead.
- Calculator is never logged as opened, and its time in front is missing (Windows 11). Done: opened Calculator several times, the last time about 2 minutes in front. Expected: an OPENED row with the time. Happened: no row. Only BLOCKED rows appear. The window in front belongs to ApplicationFrameHost.exe, so other Store apps may have the same problem (not tested).
- Installing from the ZIP does not work. Done: unpacked the ZIP and ran Install-LabControlStudentAgent.bat as administrator. Expected: it installs. Happened: 'Source package directory not found'. The script looks for dist\windows\LabControlStudentAgent, but in the ZIP the folder LabControlStudentAgent is at the top.
- The start task made by the installer can never start the kiosk. Done: installed on Windows 11 and looked at the task. Expected: the task runs C:\Program Files\LabControlStudentAgent\LabControlStudentAgent.exe. Happened: the quotes around the path are lost, so Windows tries to run C:\Program and reports 'file not found' (-2147024894). The installer still says it succeeded, because it then starts the kiosk directly one time.
- The start task does not start on battery, stops when the PC goes to battery, and stops after 72 hours (Windows default settings). Seen in the task's settings, not tried out. On a laptop without its charger the kiosk would not start even if the path were right.
- After a restart the installed kiosk does not run, so nothing is blocked. This follows from the broken start task (6.3). The task is also made for the admin who installs (Run As User: labadmin), so it may still not start for a student when the path is fixed (not tested).
- The uninstaller reports success to a student although it removed nothing. Done: ran uninstall-windows.ps1 as student. Expected: a message that administrator rights are needed. Happened: 'Uninstallation Completed Cleanly', exit code 0, but the program and the task were still there. It also deleted %LOCALAPPDATA%\LabControlStudentAgent of the student, the folder where logs that were not sent yet are kept (it was empty this time).
- Installing again while the kiosk is running breaks the installation. Done: ran the installer a second time. Expected: it stops the running kiosk first, or changes nothing. Happened: it deletes the installed files it can, then fails because LabControlStudentAgent.exe is in use. 243 of 257 program files and policy.json were gone, so an update on a PC with a running kiosk would leave it broken.
- The uninstaller leaves C:\ProgramData\LabControlStudentAgent with the kiosk login on the PC and does not mention it.

## Not tested, and why
- 6.7, ending the installed kiosk as student: it was not running after the restart, so there was nothing to end.
