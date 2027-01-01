package com.labcontrol.engine;

import junit.framework.TestCase;

public class ExtensionWatchTest extends TestCase {
    public void testWarnsAfterThreeMinutesOfEdgeWithoutACall() {
        var extension = new ExtensionWatch();
        for (int i = 0; i < ExtensionWatch.LIMIT - 1; i++) extension.edgeInFront();
        assertFalse(extension.isSilent());
        extension.heard();
        extension.edgeInFront();
        assertFalse("a call starts the count again", extension.isSilent());
        for (int i = 0; i < ExtensionWatch.LIMIT; i++) extension.edgeInFront();
        assertTrue(extension.isSilent());
        extension.heard();
        assertFalse(extension.isSilent());
    }
}
