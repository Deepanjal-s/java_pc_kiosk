package com.labcontrol.engine;

import java.io.IOException;

/**
 * All accounts of a PC share the one port the browser extension calls. It belongs to the account at the screen:
 * after "Switch user" the kiosk of the first account gives it up, and the other one takes it at its next check.
 */
final class BridgePort implements AutoCloseable {
    interface Opener { AutoCloseable open() throws IOException; }

    private final Opener opener;
    private AutoCloseable bridge;
    private boolean closed, reported;

    BridgePort(Opener opener) { this.opener = opener; }

    /** Returns true if the port was opened now. */
    synchronized boolean check(boolean atScreen) {
        if (!atScreen) release();
        if (!atScreen || closed || bridge != null) return false;
        try {
            bridge = opener.open();
            reported = false;
            return true;
        } catch (IOException e) {
            if (!reported) System.err.println("Could not start the managed browser bridge. Trying again.");
            reported = true;
            return false;
        }
    }

    private void release() {
        if (bridge == null) return;
        try { bridge.close(); }
        catch (Exception e) { System.err.println("Could not stop the managed browser bridge."); }
        bridge = null;
    }

    @Override
    public synchronized void close() {
        closed = true;
        release();
    }
}
