package com.labcontrol.engine;

import com.labcontrol.model.Policy;
import junit.framework.TestCase;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.TimeUnit;

public class RunningAppsTest extends TestCase {

    public void testNames() {
        assertEquals("notepad.exe", RunningApps.name("C:\\Windows\\System32\\Notepad.EXE", true));
        assertEquals("firefox.exe", RunningApps.name("/snap/firefox/8969/usr/lib/firefox/firefox", false));
        assertEquals("chrome.exe", RunningApps.name("/opt/google/chrome/chrome (deleted)", false));
        assertEquals("gedit", RunningApps.name("/usr/bin/gedit", false));
        assertEquals("notepad.exe", RunningApps.name("notepad.exe", false));
    }

    public void testLinuxBlocksOnlyTheExactName() {
        Policy policy = new Policy();
        policy.blockedApps = List.of("gedit", "firefox", "msedge.exe");
        assertTrue(ProcessMonitor.isBlocked(policy, "gedit", false));
        assertTrue(ProcessMonitor.isBlocked(policy, "firefox.exe", false));
        assertFalse(ProcessMonitor.isBlocked(policy, "ed", false));
        assertFalse(ProcessMonitor.isBlocked(policy, "gedit-helper", false));
    }

    public void testWindowsBlocksOnlyTheListedNames() {
        Policy policy = new Policy();
        policy.blockedApps = List.of("Notepad++.exe", "firefox", " calc.exe ", "");
        assertTrue(ProcessMonitor.isBlocked(policy, "notepad++.exe", true));
        assertTrue(ProcessMonitor.isBlocked(policy, "firefox.exe", true));
        assertTrue(ProcessMonitor.isBlocked(policy, "calc.exe", true));
        assertFalse(ProcessMonitor.isBlocked(policy, "notepad.exe", true));
        assertFalse(ProcessMonitor.isBlocked(policy, "msedge.exe", true));
    }

    public void testWindowsOwnAccounts() {
        assertTrue(RunningApps.isSystemAccount("NT AUTHORITY\\SYSTEM"));
        assertTrue(RunningApps.isSystemAccount("NT AUTHORITY\\LOCAL SERVICE"));
        assertFalse(RunningApps.isSystemAccount("LAB-PC\\student"));
        assertFalse(RunningApps.isSystemAccount(""));
    }

    /** Starts a copy of a harmless system program under its own name, then finds and closes only that. */
    public void testFindsAndClosesARealProgram() throws Exception {
        boolean windows = AppControl.isWindows();
        Path folder = Files.createTempDirectory("kiosk-app");
        Path program = folder.resolve(windows ? "kiosktestapp.exe" : "kiosktestapp");
        Path original = windows ? Path.of(System.getenv("SystemRoot"), "System32", "PING.EXE") : Path.of("/bin/sleep").toRealPath();
        Files.copy(original, program);
        program.toFile().setExecutable(true);
        Process process = (windows ? new ProcessBuilder(program.toString(), "-n", "30", "127.0.0.1")
                : new ProcessBuilder(program.toString(), "30")).redirectErrorStream(true)
                .redirectOutput(ProcessBuilder.Redirect.DISCARD).start();
        try {
            List<ProcessHandle> found = RunningApps.list().get(program.getFileName().toString());
            assertNotNull(found);
            assertEquals(1, found.size());
            assertEquals(process.pid(), found.get(0).pid());
            assertTrue(RunningApps.close(found));
            assertTrue(process.waitFor(5, TimeUnit.SECONDS));
            assertNull(RunningApps.list().get(program.getFileName().toString()));
        } finally {
            process.destroyForcibly().waitFor(5, TimeUnit.SECONDS);
            for (int i = 0; i < 20 && !program.toFile().delete() && Files.exists(program); i++) Thread.sleep(100);
            Files.deleteIfExists(folder);
        }
    }
}
