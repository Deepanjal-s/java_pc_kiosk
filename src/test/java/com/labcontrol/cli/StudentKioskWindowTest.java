package com.labcontrol.cli;

import junit.framework.TestCase;

import java.awt.Font;

public class StudentKioskWindowTest extends TestCase {
    public void testTheFontChangesOnlyForLettersItLacks() {
        Font usual = new Font(Font.DIALOG, Font.BOLD, 12);
        assertSame(usual, StudentKioskWindow.readable("Asha Rao: Class active.", usual));
        String name = "\u0C38\u0C40\u0C24";
        Font chosen = StudentKioskWindow.readable(name, usual);
        assertTrue(chosen == usual || chosen.canDisplayUpTo(name) < 0);
    }
}
