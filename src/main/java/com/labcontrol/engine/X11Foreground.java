package com.labcontrol.engine;

import java.io.File;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.TimeUnit;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Stream;

/** The window in front on Linux. Only X11 tells other programs; Wayland does not allow it. */
final class X11Foreground {
    private static final Pattern WINDOW = Pattern.compile("window id # (0x[0-9a-f]+)");
    private static final Pattern PID = Pattern.compile("_NET_WM_PID\\(CARDINAL\\) = (\\d+)");
    /** Why the window in front cannot be read here, or null if it can. */
    static final String UNAVAILABLE = unavailable(System.getenv("XDG_SESSION_TYPE"), System.getenv("WAYLAND_DISPLAY"),
            System.getenv("DISPLAY"), hasXprop());

    private X11Foreground() {}

    static String unavailable(String session, String wayland, String display, boolean xprop) {
        if ("wayland".equalsIgnoreCase(session) || wayland != null && !wayland.isBlank()) {
            return "Time in front is not available on Wayland.";
        }
        if (display == null || display.isBlank()) return "Time in front is not available without an X11 desktop.";
        return xprop ? null : "Time in front is not available. Install xprop (package x11-utils).";
    }

    /** Returns 0 if no window is in front or it does not name its process. */
    static long processId() {
        String window = window(xprop("-root", "_NET_ACTIVE_WINDOW"));
        return window == null ? 0 : pid(xprop("-id", window, "_NET_WM_PID"));
    }

    static String window(String output) {
        Matcher match = WINDOW.matcher(output);
        return match.find() && !match.group(1).matches("0x0+") ? match.group(1) : null;
    }

    static long pid(String output) {
        Matcher match = PID.matcher(output);
        return match.find() ? Long.parseLong(match.group(1)) : 0;
    }

    private static boolean hasXprop() {
        String path = System.getenv("PATH");
        return path != null && List.of(path.split(File.pathSeparator)).stream()
                .anyMatch(folder -> new File(folder, "xprop").canExecute());
    }

    private static String xprop(String... arguments) {
        Process process = null;
        try {
            process = new ProcessBuilder(Stream.concat(Stream.of("xprop"), Stream.of(arguments)).toList())
                    .redirectError(ProcessBuilder.Redirect.DISCARD).start();
            if (!process.waitFor(1, TimeUnit.SECONDS)) throw new IOException("xprop does not answer");
            return new String(process.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new IllegalStateException(e);
        } finally {
            if (process != null) process.destroyForcibly();
        }
    }
}
