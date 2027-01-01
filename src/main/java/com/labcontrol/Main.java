package com.labcontrol;

import com.labcontrol.cli.CommandLineApp;
import com.labcontrol.engine.ProcessMonitor;
import com.labcontrol.cli.OneWindow;
import com.labcontrol.cli.StudentKioskWindow;
import com.labcontrol.model.Policy;
import com.labcontrol.service.PolicyManager;
import com.labcontrol.service.SupabaseService;

import java.io.IOException;

public class Main {
    /** Used by the setup: gives this PC its number and says what happened. */
    private static int register(String number) {
        try {
            System.out.println("Registered. This is PC " + SupabaseService.shared().registerPc(number) + ".");
            return 0;
        } catch (IOException e) {
            System.out.println(e.getMessage());
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
        return 1;
    }

    public static void main(String[] args) {
        if (args.length > 0 && args[0].equalsIgnoreCase("--student")) {
            OneWindow only = OneWindow.open(OneWindow.folder());
            if (only == null) {
                System.out.println("The student kiosk is already running. Its window comes back.");
                return;
            }
            javax.swing.SwingUtilities.invokeLater(() -> new StudentKioskWindow(only).show());
            return;
        }
        if (args.length > 0 && args[0].equalsIgnoreCase("--register")) {
            System.exit(register(args.length > 1 ? String.join(" ", java.util.Arrays.copyOfRange(args, 1, args.length)) : ""));
        }
        if (args.length > 0 && args[0].equalsIgnoreCase("--cli")) {
            new CommandLineApp().start();
            return;
        }

        System.out.println("Lab Control Student Agent Starting Background Service...");
        PolicyManager pm = new PolicyManager();
        Policy policy = pm.load();

        System.out.println("Loaded Policy Mode: " + policy.mode);
        System.out.println("Blocked Apps: " + policy.blockedApps);

        ProcessMonitor monitor = new ProcessMonitor();
        if (!monitor.start(policy)) System.exit(1);

        System.out.println("Process monitoring active in background.");

        try {
            while (true) {
                Thread.sleep(10000);
            }
        } catch (InterruptedException e) {
            System.out.println("Student Agent background thread interrupted.");
        }
    }
}
