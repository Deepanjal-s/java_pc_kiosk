package com.labcontrol.engine;

import com.labcontrol.model.Policy;
import junit.framework.TestCase;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.PrintStream;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;

public class AppControlTest extends TestCase {

    public void testOnlySystemsWhereAppsCanBeClosedAreSupported() {
        assertTrue(AppControl.isSupported("Windows 11"));
        assertTrue(AppControl.isSupported("Linux"));
        assertFalse(AppControl.isSupported("Mac OS X"));
        assertFalse(AppControl.isSupported(""));
    }

    public void testPolicyThatCannotBeEnforcedIsReportedAsFailed() {
        assertEquals("FAILED", AppControl.status("APPLIED", true, false));
        assertEquals("APPLIED", AppControl.status("APPLIED", false, false));
        assertEquals("APPLIED", AppControl.status("APPLIED", true, true));
        assertEquals("FAILED", AppControl.status("FAILED", false, true));
    }

    public void testMonitorPausesAfterAnErrorAndPrintsItOnce() throws Exception {
        AtomicInteger rounds = new AtomicInteger();
        ProcessMonitor monitor = new ProcessMonitor("PC", null) {
            @Override
            Map<String, List<ProcessHandle>> listApps() throws IOException {
                rounds.incrementAndGet();
                throw new IOException("no process list");
            }
        };
        PrintStream original = System.err;
        ByteArrayOutputStream output = new ByteArrayOutputStream();
        Thread thread = monitor.watch(new Policy());
        System.setErr(new PrintStream(output, true));
        try {
            thread.start();
            Thread.sleep(3000);
        } finally {
            thread.interrupt();
            thread.join(3000);
            System.setErr(original);
        }
        assertFalse(thread.isAlive());
        assertEquals(2, rounds.get());
        assertEquals(1, output.toString().split("no process list", -1).length - 1);
    }
}
