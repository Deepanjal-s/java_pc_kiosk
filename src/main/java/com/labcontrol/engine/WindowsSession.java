package com.labcontrol.engine;

import com.sun.jna.Native;
import com.sun.jna.Pointer;
import com.sun.jna.ptr.IntByReference;
import com.sun.jna.ptr.PointerByReference;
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

    private interface Wtsapi32 extends StdCallLibrary {
        boolean WTSQuerySessionInformationW(Pointer server, int sessionId, int what, PointerByReference answer,
                                            IntByReference bytes);
        void WTSFreeMemory(Pointer memory);
    }

    private static final class Sessions {
        static final Wtsapi32 API = Native.load("wtsapi32", Wtsapi32.class);
    }

    private static final int THIS_SESSION = -1, CONNECT_STATE = 8, DISCONNECTED = 4;

    /** False after "Switch user", while another account is in front. True if Windows cannot be asked. */
    static boolean isAtScreen() {
        if (!AppControl.isWindows() || isService(ProcessHandle.current())) return true;
        try {
            PointerByReference answer = new PointerByReference();
            if (!Sessions.API.WTSQuerySessionInformationW(null, THIS_SESSION, CONNECT_STATE, answer,
                    new IntByReference())) return true;
            try {
                return answer.getValue().getInt(0) != DISCONNECTED;
            } finally {
                Sessions.API.WTSFreeMemory(answer.getValue());
            }
        } catch (LinkageError | RuntimeException e) {
            return true;
        }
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
