package com.labcontrol.engine;

import java.util.HashMap;
import java.util.Map;

/** Keeps the same page or app from being saved again and again, for example when a page reloads itself. */
final class Repeats {
    /** The same page counts again after this time. */
    static final long PAUSE = 5 * 60_000;
    private static final int LIMIT = 2000;
    private final Map<String, Long> saved = new HashMap<>();
    private String session;

    /** True if this was not saved in the last five minutes of this class session. */
    synchronized boolean isNew(String session, String what, long time) {
        Map<String, Long> times = saved(session);
        Long last = times.get(what);
        if (last != null && Math.abs(time - last) < PAUSE) return false;
        times.put(what, time);
        return true;
    }

    /** True only once in a class session. */
    synchronized boolean isFirst(String session, String what) {
        return saved(session).putIfAbsent(what, 0L) == null;
    }

    private Map<String, Long> saved(String current) {
        if (!current.equals(session) || saved.size() >= LIMIT) saved.clear();
        session = current;
        return saved;
    }
}
