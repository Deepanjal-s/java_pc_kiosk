package com.labcontrol.engine;

/** Tells whether this kiosk can find and close apps on the system it runs on. */
public final class AppControl {
    public static final String UNAVAILABLE = "App monitoring and blocking do not work on this system.";

    private AppControl() {}

    public static boolean isSupported() {
        return isSupported(System.getProperty("os.name", ""));
    }

    static boolean isSupported(String system) {
        return system.startsWith("Windows") || system.equals("Linux");
    }

    /** Why the time in front cannot be measured here, or null if it can. */
    public static String timeInFrontUnavailable() {
        return isWindows() ? null : X11Foreground.UNAVAILABLE;
    }

    static boolean isWindows() {
        return System.getProperty("os.name", "").startsWith("Windows");
    }

    /** A policy that needs apps to be closed has failed if this system cannot close them. */
    static String status(String status, boolean blocksApps, boolean supported) {
        return blocksApps && !supported ? "FAILED" : status;
    }
}
