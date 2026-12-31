package com.labcontrol.cli;

import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.channels.OverlappingFileLockException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;

/**
 * Allows one student window per account. The system frees the lock when the kiosk ends, however it
 * ends. The kiosk in the background (PC mode) does not use it.
 */
public final class OneWindow implements AutoCloseable {
    private final Path request;
    private final FileChannel channel;

    private OneWindow(Path request, FileChannel channel) {
        this.request = request;
        this.channel = channel;
    }

    /** The folder in the student's account that also holds logs not sent yet. */
    public static Path folder() {
        String local = System.getenv("LOCALAPPDATA");
        return local == null ? Path.of(System.getProperty("user.home"), ".kiosk")
                : Path.of(local, "LabControlStudentAgent");
    }

    /**
     * Returns null if a window is already open in this account. That window is asked to come back.
     * If the folder cannot be used, the kiosk starts anyway.
     */
    public static OneWindow open(Path folder) {
        Path request = folder.resolve("student-window.show");
        FileChannel channel = null;
        try {
            Files.createDirectories(folder);
            channel = FileChannel.open(folder.resolve("student-window.lock"),
                    StandardOpenOption.CREATE, StandardOpenOption.WRITE);
            FileLock lock;
            try {
                lock = channel.tryLock();
            } catch (OverlappingFileLockException e) {
                lock = null;
            }
            if (lock == null) {
                channel.close();
                Files.write(request, new byte[0]);
                return null;
            }
            Files.deleteIfExists(request);
        } catch (IOException e) {
            System.err.println("Could not check for a running kiosk window.");
        }
        return new OneWindow(request, channel);
    }

    /** True once after a second start. */
    boolean isAskedToShow() {
        try {
            return Files.deleteIfExists(request);
        } catch (IOException e) {
            return false;
        }
    }

    @Override
    public void close() throws IOException {
        if (channel != null) channel.close();
    }
}
