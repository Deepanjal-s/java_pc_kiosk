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
        } finally {
            Files.delete(file);
        }
        assertEquals(Set.of(), AlwaysBlocked.read(file, ManagedClass.managed(true)));
    }
}
