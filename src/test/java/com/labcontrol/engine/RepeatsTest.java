package com.labcontrol.engine;

import junit.framework.TestCase;

public class RepeatsTest extends TestCase {
    public void testSamePageCountsAgainAfterFiveMinutes() {
        Repeats repeats = new Repeats();
        assertTrue(repeats.isNew("s1", "OPENED https://example.org/a", 0));
        assertTrue(repeats.isNew("s1", "OPENED https://example.org/b", 1000));
        assertFalse(repeats.isNew("s1", "OPENED https://example.org/a", 299_999));
        assertTrue(repeats.isNew("s1", "OPENED https://example.org/a", 300_000));
        assertFalse(repeats.isNew("s1", "OPENED https://example.org/a", 599_999));
    }

    public void testTheNextStudentStartsFresh() {
        Repeats repeats = new Repeats();
        assertTrue(repeats.isNew("s1", "OPENED https://example.org/a", 0));
        assertTrue(repeats.isNew("s2", "OPENED https://example.org/a", 1000));
        assertTrue(repeats.isFirst("s2", "OPENED msedge.exe"));
        assertFalse(repeats.isFirst("s2", "OPENED msedge.exe"));
        assertTrue(repeats.isFirst("s3", "OPENED msedge.exe"));
    }
}
