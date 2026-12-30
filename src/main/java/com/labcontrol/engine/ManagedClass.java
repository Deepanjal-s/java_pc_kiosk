package com.labcontrol.engine;

import com.fasterxml.jackson.databind.JsonNode;
import com.labcontrol.service.SupabaseService;

import java.io.IOException;
import java.time.Instant;
import java.time.ZoneId;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.stream.Collectors;
import java.util.stream.Stream;

public final class ManagedClass implements AutoCloseable {
    // Class policies only affect tested application names in this inventory.
    static final Set<String> MANAGED = Set.of(
            "notepad.exe", "calc.exe", "calculatorapp.exe", "mspaint.exe",
            "chrome.exe", "msedge.exe", "firefox.exe", "brave.exe", "opera.exe",
            "winword.exe", "excel.exe", "powerpnt.exe", "vlc.exe", "code.exe",
            "teams.exe", "zoom.exe", "discord.exe", "spotify.exe", "blender.exe");
    // Apps that exist only on Linux keep their Linux name. The others share the Windows name.
    static final Set<String> LINUX_ONLY = Set.of("gedit", "gnome-text-editor", "gnome-calculator", "soffice.bin");
    private static final Set<String> MANAGED_ON_LINUX = Stream.concat(MANAGED.stream(), LINUX_ONLY.stream())
            .collect(Collectors.toUnmodifiableSet());

    private record Student(String id, String classCode, String roll, String name) {}
    private record Rules(long version, long deadline, Set<String> blocked, String status) {}

    private final SupabaseService service = SupabaseService.shared();
    private final ScheduledExecutorService heartbeat = scheduler("ClassPolicyHeartbeat");
    private final ScheduledExecutorService monitoring = scheduler("ClassProcessMonitor");
    private final String pc = service.computerName();
    private final String user = ProcessHandle.current().info().user().orElse("");
    private volatile Student student;
    private volatile Rules rules;
    private static final ZoneId REPORT_ZONE = ZoneId.of("Asia/Kolkata");
    private record Focus(Student student, String process, long startedAt, long lastSample) {}
    private Focus focus;
    private Student openFor;
    private Set<String> opened = Set.of();
    private BrowserBridge browser;
    private JsonNode websites;
    private long websiteVersion = -1;

    public ManagedClass() {
        String pairing = System.getenv("KIOSK_BROWSER_TOKEN");
        if (pairing != null && pairing.matches("[A-Za-z0-9_-]{32,128}")) {
            try { browser = new BrowserBridge(pairing, this::browserPolicy, this::browserEvent); }
            catch (IOException e) { System.err.println("Could not start the managed browser bridge."); }
        }
        heartbeat.scheduleWithFixedDelay(this::refresh, 0, 10, TimeUnit.SECONDS);
        monitoring.scheduleWithFixedDelay(this::scan, 0, 2, TimeUnit.SECONDS);
    }

    private static ScheduledExecutorService scheduler(String name) {
        return Executors.newSingleThreadScheduledExecutor(task -> {
            Thread thread = new Thread(task, name);
            thread.setDaemon(true);
            return thread;
        });
    }

    public String sessionStatus() {
        if (student == null) return "No active class";
        Rules current = rules;
        if (current == null) return "Joined. Waiting for class policy.";
        if (System.nanoTime() >= current.deadline()) return "Policy expired. Waiting for the kiosk to reconnect.";
        if (!AppControl.isSupported()) return "Class active. " + AppControl.UNAVAILABLE;
        String noTime = AppControl.timeInFrontUnavailable();
        return "Class active. Monitoring and restrictions are running." + (noTime == null ? "" : " " + noTime);
    }

    public void join(String code, String roll, String name) throws IOException, InterruptedException {
        JsonNode joined = service.control("kiosk_join_class", Map.of("p_code", code, "p_roll", roll, "p_name", name));
        if (joined.hasNonNull("error")) throw new IOException(joined.path("error").asText());
        String id = joined.path("student_session").asText();
        String classCode = joined.path("class_code").asText();
        if (id.isBlank() || classCode.isBlank()) throw new IOException("The server did not confirm a class session.");
        synchronized (this) {
            finishFocus(System.currentTimeMillis());
            rules = null;
            websites = null;
            websiteVersion = -1;
            student = new Student(id, classCode, roll, name);
        }
        heartbeat.execute(this::refresh);
    }

    private void refresh() {
        Student current = student;
        if (current == null) return;
        Rules previous = rules;
        try {
            Map<String, Object> parameters = new HashMap<>();
            parameters.put("p_student", current.id());
            parameters.put("p_applied", previous == null ? null : previous.version());
            parameters.put("p_status", previous == null ? "PENDING" : previous.status());
            JsonNode response = service.control("kiosk_heartbeat", parameters);
            synchronized (this) {
                if (student != current) return;
                if (!response.path("active").asBoolean()) {
                    finishFocus(System.currentTimeMillis());
                    student = null;
                    rules = null;
                    websites = null;
                    websiteVersion = -1;
                    System.out.println("Class ended. Class restrictions were removed.");
                    return;
                }
                Set<String> blocked = new HashSet<>();
                String status = "APPLIED";
                if (response.path("blocked").isArray()) {
                    status = applyRules(response, AppControl.isWindows(), blocked);
                } else if (previous != null) {
                    blocked.addAll(previous.blocked());
                    status = previous.status();
                } else {
                    return;
                }
                status = AppControl.status(status, !blocked.isEmpty(), AppControl.isSupported());
                long lease = Math.max(0, Math.min(120, response.path("lease_seconds").asLong()));
                rules = new Rules(response.path("version").asLong(), System.nanoTime() + TimeUnit.SECONDS.toNanos(lease),
                        Set.copyOf(blocked), status);
            }
            long version = response.path("version").asLong();
            if (browser != null && version != websiteVersion) {
                JsonNode fetched = service.control("kiosk_device_website_rules", Map.of("p_student", current.id()));
                synchronized (this) {
                    if (student == current && fetched.isArray()) {
                        websites = fetched;
                        websiteVersion = version;
                    }
                }
            }
        } catch (IOException e) {
            System.err.println("Class service temporarily unavailable.");
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    /** Adds the apps to close on this system and returns the status. A rule for the other system's apps is no failure. */
    static String applyRules(JsonNode response, boolean windows, Set<String> blocked) {
        String status = "APPLIED";
        boolean allowlist = response.path("mode").asText().equals("ALLOWLIST");
        if (allowlist) {
            blocked.addAll(managed(windows));
            blocked.remove("code.exe");
        }
        for (JsonNode process : response.path("blocked")) {
            String name = process.asText();
            if (!MANAGED.contains(name) && !LINUX_ONLY.contains(name)) status = "FAILED";
            else if (allowlist) blocked.remove(name);
            else if ("code.exe".equals(name)) status = "FAILED";
            else if (managed(windows).contains(name)) blocked.add(name);
        }
        return status;
    }

    static Set<String> managed(boolean windows) {
        return windows ? MANAGED : MANAGED_ON_LINUX;
    }

    private synchronized Map<String, ?> browserPolicy() {
        if (student == null || rules == null || websites == null) return Map.of("leaseMs", 0);
        long lease = TimeUnit.NANOSECONDS.toMillis(rules.deadline() - System.nanoTime());
        if (lease <= 0) return Map.of("leaseMs", 0);
        return Map.of("leaseMs", lease, "session", student.id(), "rules", websites);
    }

    private synchronized void browserEvent(JsonNode event) {
        if (student == null || rules == null || websites == null || System.nanoTime() >= rules.deadline()
                || !student.id().equals(event.path("session").asText())) return;
        String domain = event.path("domain").asText();
        String action = event.path("action").asText();
        if (domain.length() > 240 || !domain.matches("[a-z0-9]([a-z0-9-]*[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+")
                || !(action.equals("OPENED") || action.equals("BLOCKED"))) return;
        Student current = student;
        service.logClassActivity(pc, domain, "web:" + domain, action, current.classCode(), current.roll(), current.id());
        if (action.equals("OPENED")) {
            service.addClassUsage(current.classCode(), domain, "web:" + domain, current.name(), current.roll(), current.id());
        }
    }

    private void scan() {
        Student current = student;
        Rules currentRules = rules;
        if (current == null || currentRules == null || System.nanoTime() >= currentRules.deadline()
                || user.isBlank() || !AppControl.isSupported()) {
            synchronized (this) { finishFocus(System.currentTimeMillis()); }
            return;
        }
        Set<String> blockedLogged = new HashSet<>();
        Set<String> open = new HashSet<>();
        try (var processes = ProcessHandle.allProcesses()) {
            processes.forEach(process -> {
                if (student != current || rules != currentRules || System.nanoTime() >= currentRules.deadline()) return;
                String name = managedName(process);
                if (name == null) return;
                if (!currentRules.blocked().contains(name)) {
                    open.add(name);
                    return;
                }
                String app = UsageMonitor.getFriendlyAppName(name);
                synchronized (this) {
                    if (student != current || rules != currentRules || System.nanoTime() >= currentRules.deadline()) return;
                    if (currentRules.blocked().contains(name)) {
                        if (process.destroyForcibly()) {
                            if (blockedLogged.add(name)) {
                                service.logClassActivity(pc, app, name, "BLOCKED", current.classCode(), current.roll(), current.id());
                            }
                        } else if (process.isAlive()) {
                            rules = new Rules(currentRules.version(), currentRules.deadline(), currentRules.blocked(), "FAILED");
                        }
                    }
                }
            });
        } catch (RuntimeException e) {
            System.err.println("Unable to inspect managed applications.");
        }
        if (AppControl.timeInFrontUnavailable() == null) sampleForeground(current, currentRules);
        else logOpened(current, currentRules, open);
    }

    /** Without the window in front, an app counts as opened when it starts. Its time stays unknown. */
    private synchronized void logOpened(Student current, Rules currentRules, Set<String> open) {
        if (student != current || rules != currentRules) return;
        if (openFor != current) opened = Set.of();
        for (String process : open) {
            if (opened.contains(process)) continue;
            String app = UsageMonitor.getFriendlyAppName(process);
            service.logClassActivity(pc, app, process, "OPENED", current.classCode(), current.roll(), current.id());
            service.addClassUsage(current.classCode(), app, process, current.name(), current.roll(), current.id());
        }
        openFor = current;
        opened = open;
    }

    private String managedName(ProcessHandle process) {
        var metadata = process.info();
        if (!user.equalsIgnoreCase(metadata.user().orElse("")) || metadata.command().isEmpty()) return null;
        return RunningApps.name(process).filter(managed(AppControl.isWindows())::contains).orElse(null);
    }

    private synchronized void sampleForeground(Student current, Rules currentRules) {
        if (student != current || rules != currentRules || System.nanoTime() >= currentRules.deadline()) return;
        long now = System.currentTimeMillis();
        String process = null;
        try {
            process = ProcessHandle.of(AppControl.isWindows()
                    ? WindowsForeground.processId() : X11Foreground.processId()).map(this::managedName).orElse(null);
            if (process != null && currentRules.blocked().contains(process)) process = null;
        } catch (RuntimeException | LinkageError e) {
            finishFocus(now);
            return;
        }
        if (focus != null && focus.student() == current && focus.process().equals(process)
                && now - focus.lastSample() <= 5000 && now >= focus.lastSample()) {
            focus = new Focus(current, process, focus.startedAt(), now);
            return;
        }
        finishFocus(now);
        if (process != null) {
            focus = new Focus(current, process, now, now);
            service.logClassActivity(pc, UsageMonitor.getFriendlyAppName(process), process, "OPENED",
                    current.classCode(), current.roll(), current.id());
        }
    }

    private void finishFocus(long now) {
        Focus finished = focus;
        focus = null;
        if (finished == null) return;
        long end = Math.min(now, finished.lastSample() + 2000);
        for (long start = finished.startedAt(); start < end;) {
            long midnight = Instant.ofEpochMilli(start).atZone(REPORT_ZONE).toLocalDate().plusDays(1)
                    .atStartOfDay(REPORT_ZONE).toInstant().toEpochMilli();
            long until = Math.min(end, midnight);
            Student current = finished.student();
            service.addClassUsage(current.classCode(), UsageMonitor.getFriendlyAppName(finished.process()),
                    finished.process(), current.name(), current.roll(), current.id(), start, (until - start) / 1000);
            start = until;
        }
    }

    public void leave() {
        Student previous;
        synchronized (this) {
            finishFocus(System.currentTimeMillis());
            previous = student;
            student = null;
            rules = null;
            websites = null;
            websiteVersion = -1;
        }
        if (previous == null) return;
        try {
            service.control("kiosk_leave_class", Map.of("p_student", previous.id()));
        } catch (IOException e) {
            System.err.println("Class was left locally. Server presence will expire.");
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    @Override
    public void close() {
        leave();
        if (browser != null) browser.close();
        heartbeat.shutdownNow();
        monitoring.shutdownNow();
    }
}
