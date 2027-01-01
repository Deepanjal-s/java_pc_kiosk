package com.labcontrol.engine;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;

/** The apps this PC closes from the start of the kiosk on: one name per line, for example chrome.exe. */
final class AlwaysBlocked {
    private AlwaysBlocked() {}

    /** On Windows only administrators can change this folder. */
    static Path defaultFile() {
        String shared = System.getenv("ProgramData");
        return shared == null ? Path.of(System.getProperty("user.home"), ".kiosk", "always-blocked.txt")
                : Path.of(shared, "LabControlStudentAgent", "always-blocked.txt");
    }

    /** Without a file nothing is blocked before a class. Names the kiosk does not manage are skipped. */
    static Set<String> read(Path file, Set<String> managed) {
        if (!Files.isRegularFile(file)) return Set.of();
        Set<String> names = new HashSet<>();
        try {
            for (String line : Files.readAllLines(file)) {
                String name = line.replace("\uFEFF", "").strip().toLowerCase(Locale.ROOT);
                if (name.isEmpty() || name.startsWith("#")) continue;
                if (managed.contains(name)) names.add(name);
                else System.err.println("always-blocked.txt: this app is not known: " + name);
            }
        } catch (IOException e) {
            System.err.println("Could not read always-blocked.txt.");
        }
        return Set.copyOf(names);
    }
}
