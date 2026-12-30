package com.labcontrol.engine;

import junit.framework.TestCase;

public class X11ForegroundTest extends TestCase {

    public void testReadsXprop() {
        assertEquals("0x1a00003", X11Foreground.window("_NET_ACTIVE_WINDOW(WINDOW): window id # 0x1a00003\n"));
        assertNull(X11Foreground.window("_NET_ACTIVE_WINDOW(WINDOW): window id # 0x0\n"));
        assertNull(X11Foreground.window("_NET_ACTIVE_WINDOW:  not found.\n"));
        assertEquals(4321, X11Foreground.pid("_NET_WM_PID(CARDINAL) = 4321\n"));
        assertEquals(0, X11Foreground.pid("_NET_WM_PID:  not found.\n"));
    }

    public void testOnlyX11IsAvailable() {
        assertNull(X11Foreground.unavailable("x11", null, ":0", true));
        assertTrue(X11Foreground.unavailable("wayland", null, ":0", true).contains("Wayland"));
        assertTrue(X11Foreground.unavailable(null, "wayland-0", ":0", true).contains("Wayland"));
        assertNotNull(X11Foreground.unavailable("tty", null, null, true));
        assertTrue(X11Foreground.unavailable("x11", null, ":0", false).contains("xprop"));
    }
}
