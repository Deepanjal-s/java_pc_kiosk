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
