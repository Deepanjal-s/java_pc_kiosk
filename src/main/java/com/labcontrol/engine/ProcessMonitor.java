package com.labcontrol.engine;

import com.labcontrol.model.Policy;
import com.labcontrol.service.SupabaseService;

import java.io.IOException;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;

public class ProcessMonitor {

    private final SupabaseService supabaseService;
    private final String pcName;
    private final AtomicBoolean started = new AtomicBoolean();

    public ProcessMonitor() {
        this(SupabaseService.shared().computerName(), SupabaseService.shared());
    }

    public ProcessMonitor(String pcName, SupabaseService supabaseService) {
        this.pcName = pcName;
        this.supabaseService = supabaseService;
    }

    /** Returns false if this system cannot be monitored. */
    public boolean start(Policy policy) {
        if (!AppControl.isSupported()) {
            System.err.println(AppControl.UNAVAILABLE);
            return false;
        }
        if (!started.compareAndSet(false, true)) {
            return true;
        }
        watch(policy).start();
        return true;
    }

    Map<String, List<ProcessHandle>> listApps() throws IOException {
        return RunningApps.list();
    }

    static boolean isBlocked(Policy policy, String processName, boolean windows) {
        if (!windows) {
            return policy.blockedApps.stream().map(app -> RunningApps.name(app, false)).anyMatch(processName::equals);
        }
        return policy.blockedApps.stream().map(app -> app.strip().toLowerCase(Locale.ROOT))
                .anyMatch(app -> processName.equals(app) || processName.equals(app + ".exe"));
    }

    Thread watch(Policy policy) {
        return new Thread(() -> {

            Set<String> previousProcesses = new HashSet<>();
            boolean isBaselineEstablished = false;
            String lastError = null;

            while (true) {
                try {
                    Map<String, List<ProcessHandle>> apps = listApps();
                    String notClosed = null;
                    Set<String> seen = new HashSet<>();
                    for (var app : apps.entrySet()) {
                        String processName = app.getKey();
                        boolean blocked = !UsageMonitor.isIgnoredProcess(processName)
                                && isBlocked(policy, processName, AppControl.isWindows());
                        if (!blocked && !RunningApps.isLogged(processName, app.getValue())) continue;
                        seen.add(processName);
                        if (!isBaselineEstablished) continue;
                        if (!previousProcesses.contains(processName)) {
                            String appName = UsageMonitor.getFriendlyAppName(processName);
                            String action = blocked ? "BLOCKED" : "OPENED";
                            System.out.println("[" + action + "] " + appName + " (" + processName + ") on " + pcName);
                            supabaseService.logActivity(pcName, appName, processName, action);
                        }
                        if (blocked && !RunningApps.close(app.getValue())) notClosed = processName;
                    }
                    isBaselineEstablished = true;
                    previousProcesses = seen;
                    if (notClosed != null) throw new IOException("Could not close " + notClosed);
                    lastError = null;
                } catch (Exception e) {
                    // The same error is printed once, not every round.
                    if (!String.valueOf(e.getMessage()).equals(lastError)) {
                        lastError = String.valueOf(e.getMessage());
                        System.err.println("Error in ProcessMonitor loop: " + lastError);
                    }
                }
                try {
                    Thread.sleep(2000);
                } catch (InterruptedException e) {
                    return;
                }
            }

        }, "ProcessMonitorThread");
    }
}
