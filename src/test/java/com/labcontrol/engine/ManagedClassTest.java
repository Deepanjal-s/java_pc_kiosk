package com.labcontrol.engine;

import com.fasterxml.jackson.databind.ObjectMapper;
import junit.framework.TestCase;

import java.util.HashSet;
import java.util.Set;

public class ManagedClassTest extends TestCase {

    private final Set<String> blocked = new HashSet<>();

    private String apply(String mode, String names, boolean windows) throws Exception {
        blocked.clear();
        return ManagedClass.applyRules(new ObjectMapper().readTree(
                "{\"mode\":\"" + mode + "\",\"blocked\":" + names + "}"), windows, blocked);
    }

    public void testBlockListWithNamesOfBothSystems() throws Exception {
        String names = "[\"firefox.exe\",\"notepad.exe\",\"gedit\"]";
        assertEquals("APPLIED", apply("BLOCKLIST", names, false));
        assertEquals(Set.of("firefox.exe", "notepad.exe", "gedit"), blocked);
        assertEquals("APPLIED", apply("BLOCKLIST", names, true));
        assertEquals(Set.of("firefox.exe", "notepad.exe"), blocked);
    }

    public void testAllowListClosesWhatWasNotAllowed() throws Exception {
        assertEquals("APPLIED", apply("ALLOWLIST", "[\"gedit\"]", false));
        assertFalse(blocked.contains("gedit"));
        assertTrue(blocked.contains("firefox.exe"));
        assertTrue(blocked.contains("soffice.bin"));
        assertEquals("APPLIED", apply("ALLOWLIST", "[\"gedit\"]", true));
        assertFalse(blocked.contains("soffice.bin"));
        assertEquals(19, blocked.size());
    }

    public void testUnknownAppsStillFail() throws Exception {
        assertEquals("FAILED", apply("BLOCKLIST", "[\"game.exe\"]", true));
        assertEquals("FAILED", apply("BLOCKLIST", "[\"game\"]", false));
        assertTrue(blocked.isEmpty());
    }

    private static ManagedClass.Visit visit(String domain, String url, String title, long time) {
        var event = new ObjectMapper().createObjectNode().put("domain", domain).put("action", "OPENED").put("time", time);
        if (url != null) event.put("url", url);
        if (title != null) event.put("title", title);
        return ManagedClass.visit(event, 100_000);
    }

    public void testVisitKeepsTheAddressOfItsOwnSiteOnly() {
        String page = "https://example.org/a?q=1|2#x";
        assertEquals(new ManagedClass.Visit("example.org", "OPENED", page, "A page", 99_000),
                visit("example.org", page, " A page ", 99_000));
        assertEquals("http://example.org:8080/", visit("example.org", "http://example.org:8080/", null, 0).address());
        for (String wrong : new String[] {"https://other.example/", "https://example.org.other.example/",
                "https://user:pass@example.org/", "https://example.org@other.example/", "javascript:alert(1)", "x", ""}) {
            var visit = visit("example.org", wrong, null, 99_000);
            assertNotNull("the visit still counts", visit);
            assertNull(wrong, visit.address());
        }
        assertNull("older extension without an address", visit("example.org", null, null, 99_000).address());
        assertNull(visit("not a site", page, null, 99_000));
    }

    public void testVisitLimitsLengthAndTime() {
        var visit = visit("example.org", "https://example.org/" + "a".repeat(3000), "\uD83D\uDE00".repeat(400), 99_000);
        assertEquals(2000, visit.address().length());
        assertEquals(300, visit.title().codePointCount(0, visit.title().length()));
        assertEquals("a time in the future is not believed", 100_000, visit("example.org", null, null, 100_001).time());
        assertEquals("nor one long ago", 100_000, visit("example.org", null, null, 1).time());
    }

    public void testVisualStudioCodeIsBlockedLikeOtherApps() throws Exception {
        for (boolean windows : new boolean[] {true, false}) {
            assertEquals("APPLIED", apply("BLOCKLIST", "[\"code.exe\"]", windows));
            assertEquals(Set.of("code.exe"), blocked);
            assertEquals("APPLIED", apply("ALLOWLIST", "[]", windows));
            assertTrue(blocked.contains("code.exe"));
            assertEquals("APPLIED", apply("ALLOWLIST", "[\"code.exe\"]", windows));
            assertFalse(blocked.contains("code.exe"));
        }
        assertEquals("code.exe", RunningApps.name("/usr/share/code/code", false));
        assertEquals("code.exe", RunningApps.name("C:\\Programs\\Microsoft VS Code\\Code.exe", true));
    }
}
