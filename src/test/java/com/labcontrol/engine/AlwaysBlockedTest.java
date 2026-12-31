package com.labcontrol.engine;

import junit.framework.TestCase;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Set;

public class AlwaysBlockedTest extends TestCase {
    public void testReadsKnownAppsOnly() throws Exception {
        Path file = Files.createTempFile("always-blocked", ".txt");
        try {
            Files.writeString(file, "\uFEFF# browsers\r\nChrome.exe\r\n\r\n firefox.exe \r\nexplorer.exe\r\n");
            assertEquals(Set.of("chrome.exe", "firefox.exe"), AlwaysBlocked.read(file, ManagedClass.managed(true)));
            Files.writeString(file, "Vivaldi.exe\nmsedgewebview2.exe\n");
            assertEquals("a browser the rules do not know", Set.of("vivaldi.exe"),
                    AlwaysBlocked.read(file, ManagedClass.managed(true)));
        } finally {
            Files.delete(file);
        }
        for (String name : AlwaysBlocked.OTHER_BROWSERS) assertFalse(name, name.startsWith("msedge"));
        assertEquals(Set.of(), AlwaysBlocked.read(file, ManagedClass.managed(true)));
    }

    public void testLinuxNames() {
        assertEquals("chromium.exe", AlwaysBlocked.onLinux("/snap/chromium/3000/usr/lib/chromium-browser/chrome"));
        assertEquals("chrome.exe", AlwaysBlocked.onLinux("/opt/google/chrome/chrome"));
        assertEquals("chrome.exe", AlwaysBlocked.onLinux("/opt/google/chrome/chrome (deleted)"));
        assertEquals("msedge.exe", AlwaysBlocked.onLinux("/opt/microsoft/msedge/msedge"));
        for (String other : new String[] {"/opt/google/chrome-beta/chrome", "/app/extra/chrome", "/home/a/chrome/chrome",
                "/app/chromium/chromium", "/app/extra/msedge", "/opt/microsoft/msedge-dev/msedge"}) {
            assertEquals(other, "chromium.exe", AlwaysBlocked.onLinux(other));
        }
        assertEquals("brave.exe", AlwaysBlocked.onLinux("/snap/brave/500/opt/brave.com/brave/brave"));
        assertEquals("brave.exe", AlwaysBlocked.onLinux("/app/brave/brave"));
        assertEquals("opera.exe", AlwaysBlocked.onLinux("/snap/opera/400/usr/lib/x86_64-linux-gnu/opera/opera"));
        assertEquals("opera.exe", AlwaysBlocked.onLinux("/usr/lib/x86_64-linux-gnu/opera-beta/opera-beta"));
        assertEquals("librewolf.exe", AlwaysBlocked.onLinux("/usr/lib/librewolf/librewolf-bin"));
        assertEquals("gnome-shell", AlwaysBlocked.onLinux("/usr/bin/gnome-shell"));
        assertEquals("other-firefox.exe", AlwaysBlocked.onLinux("/app/lib/firefox/firefox"));
        assertEquals("other-firefox.exe", AlwaysBlocked.onLinux("/home/a/tor-browser/Browser/firefox.real"));
        assertEquals("other-firefox.exe", AlwaysBlocked.onLinux("/snap/firefox/8969/usr/lib/firefox/firefox"));
        assertEquals("other-firefox.exe", AlwaysBlocked.onLinux("/home/a/firefox/firefox"));
        assertEquals("firefox.exe", AlwaysBlocked.onLinux("/opt/workshop-kiosk/firefox/firefox", "https://example.org/"));
        assertEquals("firefox.exe", AlwaysBlocked.onLinux("/opt/workshop-kiosk/firefox/firefox-bin"));
        assertEquals("other-firefox.exe", AlwaysBlocked.onLinux("/usr/lib/firefox/firefox-bin"));
        assertEquals("other-firefox.exe", AlwaysBlocked.onLinux("/opt/workshop-kiosk/firefox/firefox", "--safe-mode"));
        assertEquals("vivaldi.exe", AlwaysBlocked.onLinux("/opt/vivaldi/vivaldi-bin"));
        assertEquals("epiphany.exe", AlwaysBlocked.onLinux("/usr/bin/epiphany"));
    }
}
