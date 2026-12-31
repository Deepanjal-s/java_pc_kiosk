package com.labcontrol.engine;

import junit.framework.TestCase;

import java.net.InetAddress;
import java.net.ServerSocket;

public class BridgePortTest extends TestCase {
    public void testThePortFollowsTheAccountAtTheScreen() throws Exception {
        int port;
        try (var free = new ServerSocket(0, 8, InetAddress.getLoopbackAddress())) { port = free.getLocalPort(); }
        BridgePort.Opener opener = () -> new ServerSocket(port, 8, InetAddress.getLoopbackAddress());
        try (var first = new BridgePort(opener); var second = new BridgePort(opener)) {
            assertTrue(first.check(true));
            assertFalse("already open", first.check(true));
            assertFalse("the first kiosk still has the port", second.check(true));
            assertFalse(first.check(false));
            assertTrue("a later check gets it", second.check(true));
            assertFalse(first.check(true));
            second.close();
            assertFalse("closed for good", second.check(true));
            assertTrue(first.check(true));
        }
    }
}
