package com.labcontrol.engine;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;

/** Finds and closes running programs with Java's own process functions. */
final class RunningApps {
    private RunningApps() {}

    /**
     * The program's file name in lower case. On Linux a program from the managed list gets its
     * Windows name (firefox becomes firefox.exe), so one rule works on both systems.
     */
    static Optional<String> name(ProcessHandle process) {
        return process.info().command().map(path -> name(path, AppControl.isWindows()));
    }

    static String name(String path, boolean windows) {
        String file = path.substring(Math.max(path.lastIndexOf('/'), windows ? path.lastIndexOf('\\') : -1) + 1)
                .toLowerCase(Locale.ROOT);
        if (windows) return file;
        // Linux adds this to a program that was updated while it runs.
        if (file.endsWith(" (deleted)")) file = file.substring(0, file.length() - " (deleted)".length());
        return ManagedClass.MANAGED.contains(file + ".exe") ? file + ".exe" : file;
    }

    /** All programs whose path this user may read, without the kiosk itself. */
    static Map<String, List<ProcessHandle>> list() {
        Map<String, List<ProcessHandle>> apps = new HashMap<>();
        long self = ProcessHandle.current().pid();
        try (var processes = ProcessHandle.allProcesses()) {
            processes.filter(process -> process.pid() != self).forEach(process -> name(process)
                    .ifPresent(name -> apps.computeIfAbsent(name, key -> new ArrayList<>()).add(process)));
        }
        return apps;
    }

    /** Returns false if a program could not be closed. */
    static boolean close(List<ProcessHandle> processes) {
        boolean closed = true;
        for (ProcessHandle process : processes) closed &= process.destroyForcibly() || !process.isAlive();
        return closed;
    }

    /**
     * On Windows, programs that only Windows itself runs are not written down. Linux runs many
     * small helpers, so only known apps are written down there.
     */
    static boolean isLogged(String name, List<ProcessHandle> processes) {
        if (!AppControl.isWindows()) return ManagedClass.managed(false).contains(name);
        return name.endsWith(".exe") && !UsageMonitor.isIgnoredProcess(name)
                && !processes.stream().allMatch(process -> isSystemAccount(process.info().user().orElse("")));
    }

    /** Windows' own accounts, as an English Windows names them. */
    static boolean isSystemAccount(String user) {
        String account = user.toUpperCase(Locale.ROOT);
        return account.startsWith("NT AUTHORITY\\") || account.startsWith("NT SERVICE\\");
    }
}
