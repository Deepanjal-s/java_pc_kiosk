package com.labcontrol.engine;

import com.sun.jna.Native;
import com.sun.jna.Pointer;
import com.sun.jna.WString;
import com.sun.jna.ptr.IntByReference;
import com.sun.jna.win32.StdCallLibrary;

final class WindowsForeground {
    // Store apps such as Calculator show their window inside a frame that belongs to Windows.
    private static final String STORE_APP_FRAME = "ApplicationFrameWindow";
    private static final WString STORE_APP_WINDOW = new WString("Windows.UI.Core.CoreWindow");

    private WindowsForeground() {}

    private interface User32 extends StdCallLibrary {
        Pointer GetForegroundWindow();
        int GetWindowThreadProcessId(Pointer window, IntByReference processId);
        int GetClassNameW(Pointer window, char[] name, int length);
        Pointer FindWindowExW(Pointer parent, Pointer after, WString className, WString title);
    }

    private static final class Windows {
        static final User32 API = Native.load("user32", User32.class);
    }

    static long processId() {
        Pointer window = Windows.API.GetForegroundWindow();
        if (window == null) return 0;
        char[] name = new char[256];
        Windows.API.GetClassNameW(window, name, name.length);
        if (STORE_APP_FRAME.equals(Native.toString(name))) {
            Pointer app = Windows.API.FindWindowExW(window, null, STORE_APP_WINDOW, null);
            if (app != null) window = app;
        }
        IntByReference pid = new IntByReference();
        Windows.API.GetWindowThreadProcessId(window, pid);
        return Integer.toUnsignedLong(pid.getValue());
    }
}
