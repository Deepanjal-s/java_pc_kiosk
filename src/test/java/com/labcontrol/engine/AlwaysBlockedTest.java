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
}
