package com.labcontrol.engine;

/** Notices that the browser is in use but its extension does not call the kiosk, so opened pages are not saved. */
final class ExtensionWatch {
    /** The extension calls every 30 seconds. The window in front is looked at every 2 seconds, so this is 3 minutes. */
    static final int LIMIT = 90;
    private int withoutCall;

    synchronized void heard() { withoutCall = 0; }

    synchronized void browserInFront() { if (withoutCall < LIMIT) withoutCall++; }

    synchronized boolean isSilent() { return withoutCall >= LIMIT; }
}
