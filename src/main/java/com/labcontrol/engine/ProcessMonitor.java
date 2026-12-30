package com.labcontrol.engine;

import com.labcontrol.model.Policy;
import com.labcontrol.service.SupabaseService;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.util.HashSet;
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

    Process listProcesses() throws IOException {
        return Runtime.getRuntime().exec("tasklist");
    }

    Thread watch(Policy policy) {
        return new Thread(() -> {

            Set<String> previousProcesses = new HashSet<>();
            boolean isBaselineEstablished = false;
            String lastError = null;

            while (true) {
                try {
                    Set<String> currentProcesses = new HashSet<>();
                    Process process = listProcesses();

                    try (BufferedReader reader = new BufferedReader(
                            new InputStreamReader(process.getInputStream())
                    )) {
                        String line;
                        while ((line = reader.readLine()) != null) {
                            String lowerLine = line.toLowerCase();
                            if (!lowerLine.contains(".exe")) continue;
                            String processName = line.split("\\s+")[0].toLowerCase();
                            currentProcesses.add(processName);
                        }
                    }

                    if (!isBaselineEstablished) {
                        previousProcesses.addAll(currentProcesses);
                        isBaselineEstablished = true;
                    } else {
                        for (String processName : currentProcesses) {
                            if (UsageMonitor.isIgnoredProcess(processName)) {
                                continue;
                            }
                            if (!previousProcesses.contains(processName)) {
                                String appName = UsageMonitor.getFriendlyAppName(processName);
                                boolean isBlocked = policy.blockedApps.stream()
                                        .anyMatch(app -> processName.contains(app.toLowerCase()) || app.toLowerCase().contains(processName.replace(".exe", "")));

                                if (isBlocked) {
                                    System.out.println("[BLOCKED] " + appName + " (" + processName + ") on " + pcName);
                                    supabaseService.logActivity(pcName, appName, processName, "BLOCKED");
                                    Runtime.getRuntime().exec("taskkill /F /IM " + processName);
                                } else {
                                    System.out.println("[OPENED] " + appName + " (" + processName + ") on " + pcName);
                                    supabaseService.logActivity(pcName, appName, processName, "OPENED");
                                }
                            } else {
                                boolean isBlocked = policy.blockedApps.stream()
                                        .anyMatch(app -> processName.contains(app.toLowerCase()) || app.toLowerCase().contains(processName.replace(".exe", "")));
                                if (isBlocked) {
                                    Runtime.getRuntime().exec("taskkill /F /IM " + processName);
                                }
                            }
                        }
                        previousProcesses = currentProcesses;
                    }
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
