package com.labcontrol.cli;

import junit.framework.TestCase;

import java.nio.file.Files;
import java.nio.file.Path;

public class OneWindowTest extends TestCase {

    public void testASecondStartBringsTheFirstWindowBack() throws Exception {
        Path folder = Files.createTempDirectory("kiosk-window");
        try {
            try (OneWindow first = OneWindow.open(folder)) {
                assertNotNull(first);
                assertFalse(first.isAskedToShow());
                assertNull(OneWindow.open(folder));
                assertTrue(first.isAskedToShow());
                assertFalse(first.isAskedToShow());
            }
            try (OneWindow next = OneWindow.open(folder)) {
                assertNotNull(next);
            }
        } finally {
            Files.deleteIfExists(folder.resolve("student-window.lock"));
            Files.deleteIfExists(folder.resolve("student-window.show"));
            Files.deleteIfExists(folder);
        }
    }

    /** Holds the window like a running kiosk, until it is ended by force. */
    public static final class Holder {
        public static void main(String[] args) throws Exception {
            System.out.println(OneWindow.open(Path.of(args[0])) != null);
            Thread.sleep(60_000);
        }
    }

    public void testAKioskEndedByForceFreesTheWindow() throws Exception {
        Path folder = Files.createTempDirectory("kiosk-window");
        Process kiosk = new ProcessBuilder(Path.of(System.getProperty("java.home"), "bin", "java").toString(), "-cp",
                System.getProperty("java.class.path"), Holder.class.getName(), folder.toString())
                .redirectError(ProcessBuilder.Redirect.DISCARD).start();
        try {
            assertEquals("true", kiosk.inputReader().readLine());
            assertNull("only one kiosk", OneWindow.open(folder));
            kiosk.destroyForcibly().waitFor();
            try (OneWindow next = OneWindow.open(folder)) {
                assertNotNull(next);
                assertFalse("the old request is gone", next.isAskedToShow());
            }
        } finally {
            kiosk.destroyForcibly().waitFor();
            Files.deleteIfExists(folder.resolve("student-window.lock"));
            Files.deleteIfExists(folder.resolve("student-window.show"));
            Files.deleteIfExists(folder);
        }
    }

    public void testStartsAnywayIfTheFolderCannotBeUsed() throws Exception {
        Path file = Files.createTempFile("kiosk-window", ".txt");
        try (OneWindow window = OneWindow.open(file)) {
            assertNotNull(window);
            assertFalse(window.isAskedToShow());
        } finally {
            Files.deleteIfExists(file);
        }
    }
}
