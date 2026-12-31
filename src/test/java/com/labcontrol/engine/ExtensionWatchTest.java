package com.labcontrol.engine;

import junit.framework.TestCase;

public class ExtensionWatchTest extends TestCase {
    public void testWarnsAfterThreeMinutesOfEdgeWithoutACall() {
        var extension = new ExtensionWatch();
        for (int i = 0; i < ExtensionWatch.LIMIT - 1; i++) extension.browserInFront();
        assertFalse(extension.isSilent());
        extension.heard();
        extension.browserInFront();
        assertFalse("a call starts the count again", extension.isSilent());
        for (int i = 0; i < ExtensionWatch.LIMIT; i++) extension.browserInFront();
        assertTrue(extension.isSilent());
        extension.heard();
        assertFalse(extension.isSilent());
    }
}
