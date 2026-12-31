package com.labcontrol.engine;

import com.sun.jna.Native;
import com.sun.jna.ptr.IntByReference;
import com.sun.jna.win32.StdCallLibrary;

/** Windows runs its own services in session 0. People's programs always run in a higher one. */
final class WindowsSession {
    private WindowsSession() {}

    private interface Kernel32 extends StdCallLibrary {
        boolean ProcessIdToSessionId(int processId, IntByReference sessionId);
    }

    private static final class Holder {
        static final Kernel32 API = Native.load("kernel32", Kernel32.class);
    }

    /** False also for a program that has already ended, and if Windows cannot be asked. */
    static boolean isService(ProcessHandle process) {
        try {
            IntByReference session = new IntByReference();
            return Holder.API.ProcessIdToSessionId((int) process.pid(), session) && session.getValue() == 0;
        } catch (LinkageError e) {
            // Some locked-down PCs do not let JNA load. Monitoring must go on.
            return false;
        }
    }
}
