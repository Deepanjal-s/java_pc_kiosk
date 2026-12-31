package com.labcontrol.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpServer;
import junit.framework.TestCase;

import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicBoolean;

public class SupabaseServiceTest extends TestCase {
    public void testRegisteredPcUsesItsKeyAndKeepsOneNumber() throws Exception {
        var folder = Files.createTempDirectory("kiosk-register-test");
        var file = folder.resolve("pc.properties");
        var calls = new LinkedBlockingQueue<JsonNode>();
        var keys = new LinkedBlockingQueue<String>();
        var refused = new AtomicBoolean();
        var json = new ObjectMapper();
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/rest/v1/rpc/", exchange -> {
            JsonNode body = json.readTree(exchange.getRequestBody());
            boolean register = exchange.getRequestURI().getPath().endsWith("kiosk_register_pc");
            if (register) calls.add(body);
            String key = exchange.getRequestHeaders().getFirst("x-kiosk-key");
            keys.add((register ? "register " : "event ") + key);
            assertNull(exchange.getRequestHeaders().getFirst("Authorization"));
            boolean refuse = refused.get();
            byte[] answer = (refuse ? "{\"code\":\"42501\"}" : body.path("p_number").asText().equals("9")
                    ? "{\"error\":\"PC 9 is already registered from another computer.\"}"
                    : register ? "{\"pc_name\":\"2\",\"again\":false}" : "{\"registered\":true}").getBytes(StandardCharsets.UTF_8);
            try (exchange) {
                exchange.sendResponseHeaders(refuse ? 401 : 200, answer.length);
                exchange.getResponseBody().write(answer);
            }
        });
        server.start();
        URI origin = URI.create("http://127.0.0.1:" + server.getAddress().getPort());
        var spool = folder.resolve("spool");
        var service = new SupabaseService(origin, "test", file, spool);
        try {
            assertTrue(service.needsPcNumber());
            try {
                service.registerPc("9", "a".repeat(64));
                fail("A number of another computer must be refused");
            } catch (java.io.IOException e) {
                assertEquals("PC 9 is already registered from another computer.", e.getMessage());
            }
            assertTrue(service.needsPcNumber());
            assertFalse(Files.exists(file));
            assertEquals("2", service.registerPc("2", "a".repeat(64)));
            assertFalse(service.needsPcNumber());
            assertEquals("2", service.computerName());
            calls.take();
            String key = calls.take().path("p_key").asText();
            assertTrue(key.matches("[0-9a-f]{64}"));
            assertEquals("register null", keys.take());
            assertEquals("register null", keys.take());
            service.logActivity("2", "Edge", "msedge.exe", "OPENED");
            service.sendNow();
            assertEquals("event " + key, keys.poll(10, TimeUnit.SECONDS));

            // An event the server refuses is put aside. It must not hold up the next ones.
            refused.set(true);
            service.logActivity("2", "Edge", "msedge.exe", "OPENED");
            service.sendNow();
            for (int i = 0; i < 100 && !hasRejected(spool); i++) Thread.sleep(100);
            assertTrue(hasRejected(spool));
        } finally {
            service.stopWriter();
        }
        var restarted = new SupabaseService(origin, "test", file, folder.resolve("spool2"));
        assertEquals("2", restarted.computerName());
        restarted.stopWriter();
        // The registration belongs to one server. With another project the PC asks for its number again.
        var elsewhere = new SupabaseService(URI.create("http://localhost:9"), "test", file, folder.resolve("spool3"));
        assertTrue(elsewhere.needsPcNumber());
        elsewhere.stopWriter();
        server.stop(0);
    }

    /** Answers every connection with the same bytes and keeps it open. */
    private static java.net.ServerSocket answering(String answer) throws java.io.IOException {
        var server = new java.net.ServerSocket(0, 8, java.net.InetAddress.getLoopbackAddress());
        Thread worker = new Thread(() -> {
            try {
                while (true) {
                    var socket = server.accept();
                    var in = socket.getInputStream();
                    var head = new StringBuilder();
                    while (head.indexOf("\r\n\r\n") < 0) head.append((char) in.read());
                    var length = java.util.regex.Pattern.compile("(?i)content-length: (\\d+)").matcher(head);
                    if (length.find()) in.readNBytes(Integer.parseInt(length.group(1)));
                    socket.getOutputStream().write(answer.getBytes(StandardCharsets.US_ASCII));
                }
            } catch (java.io.IOException ignored) {
                // The test is over.
            }
        });
        worker.setDaemon(true);
        worker.start();
        return server;
    }

    private static SupabaseService unregistered(String scheme, java.net.ServerSocket server, java.nio.file.Path folder) {
        return new SupabaseService(URI.create(scheme + "://127.0.0.1:" + server.getLocalPort()), "test",
                folder.resolve("pc.properties"), folder.resolve("spool"));
    }

    public void testAWrongPcClockIsCorrectedWithTheTimeOfTheServer() throws Exception {
        for (long hours : new long[] {-5, 0, 5}) {
            var folder = Files.createTempDirectory("kiosk-clock-test");
            var date = java.time.format.DateTimeFormatter.RFC_1123_DATE_TIME.format(
                    java.time.ZonedDateTime.now(java.time.ZoneOffset.UTC).plusHours(hours));
            try (var server = answering("HTTP/1.1 200 OK\r\nDate: " + date + "\r\nContent-Length: 2\r\n\r\n{}")) {
                var service = unregistered("http", server, folder);
                service.control("kiosk_join_student", java.util.Map.of());
                service.logActivity("2", "Edge", "msedge.exe", "OPENED");
                service.stopWriter();
                try (var files = Files.list(folder.resolve("spool"))) {
                    long saved = new ObjectMapper().readTree(files.findFirst().orElseThrow().toFile())
                            .path("fields").path("timestamp").asLong();
                    long expected = System.currentTimeMillis() + TimeUnit.HOURS.toMillis(hours);
                    assertTrue("off by " + (saved - expected), Math.abs(saved - expected) < 10_000);
                }
            }
        }
    }

    public void testALineThatDropsInTheMiddleOfAnAnswerEndsTheCall() throws Exception {
        var folder = Files.createTempDirectory("kiosk-stall-test");
        try (var server = answering("HTTP/1.1 200 OK\r\nContent-Length: 50\r\n\r\n{")) {
            var service = unregistered("http", server, folder);
            var ended = new LinkedBlockingQueue<String>();
            Thread call = new Thread(() -> {
                try { ended.add(service.control("kiosk_heartbeat", java.util.Map.of()).toString()); }
                catch (Exception e) { ended.add(e.getMessage()); }
            });
            call.setDaemon(true);
            call.start();
            assertEquals("No connection to the server. Check the internet and try again.", ended.poll(20, TimeUnit.SECONDS));
            service.stopWriter();
        }
    }

    /** For a PC whose clock is wrong by months every certificate is out of date. */
    public void testWithoutASecureConnectionTheClockIsNamed() throws Exception {
        var folder = Files.createTempDirectory("kiosk-secure-test");
        var store = folder.resolve("server.p12");
        char[] word = "made-up".toCharArray();
        assertEquals(0, new ProcessBuilder(java.nio.file.Path.of(System.getProperty("java.home"), "bin", "keytool").toString(),
                "-genkeypair", "-keyalg", "EC", "-dname", "CN=127.0.0.1", "-startdate", "-800d", "-validity", "30",
                "-keystore", store.toString(), "-storepass", "made-up").redirectErrorStream(true)
                .redirectOutput(ProcessBuilder.Redirect.DISCARD).start().waitFor());
        var keys = javax.net.ssl.KeyManagerFactory.getInstance(javax.net.ssl.KeyManagerFactory.getDefaultAlgorithm());
        keys.init(java.security.KeyStore.getInstance(store.toFile(), word), word);
        var secure = javax.net.ssl.SSLContext.getInstance("TLS");
        secure.init(keys.getKeyManagers(), null, null);
        var server = com.sun.net.httpserver.HttpsServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.setHttpsConfigurator(new com.sun.net.httpserver.HttpsConfigurator(secure));
        server.start();
        var service = new SupabaseService(URI.create("https://127.0.0.1:" + server.getAddress().getPort()), "test",
                folder.resolve("pc.properties"), folder.resolve("spool"));
        try {
            service.publicCall("verify_student_class_pin", java.util.Map.of());
            fail("There is no secure connection");
        } catch (java.io.IOException e) {
            assertEquals("No secure connection to the server. Check the date and time of this PC.", e.getMessage());
        } finally {
            service.stopWriter();
            server.stop(0);
        }
    }

    /** What a power cut or a refused record leaves behind must not hold up the others. Names keep their letters. */
    public void testBrokenFilesAndOneRefusedRecordDoNotStopTheRest() throws Exception {
        var folder = Files.createTempDirectory("kiosk-broken-test");
        Files.writeString(folder.resolve("1-half.tmp"), "{\"kind\":\"usa");
        Files.writeString(folder.resolve("1-half.json"), "{\"kind\":\"usa");
        Files.writeString(folder.resolve("1-empty.json"), "");
        String name = "\u0C38\u0C40\u0C24 \u0938\u0940\u0924\u093E";
        var calls = new AtomicInteger();
        var saved = new LinkedBlockingQueue<String>();
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/", exchange -> {
            JsonNode body = new ObjectMapper().readTree(exchange.getRequestBody());
            boolean signIn = exchange.getRequestURI().getPath().startsWith("/auth/"), refuse = false;
            if (!signIn) calls.incrementAndGet();
            for (JsonNode event : body.path("p_events")) refuse |= event.path("fields").path("app_name").asText().equals("bad");
            if (!refuse) for (JsonNode event : body.path("p_events")) saved.add(event.path("fields").path("student_name").asText());
            byte[] answer = "{\"access_token\":\"token\",\"expires_in\":3600}".getBytes(StandardCharsets.UTF_8);
            try (exchange) {
                exchange.sendResponseHeaders(refuse ? 403 : 200, answer.length);
                exchange.getResponseBody().write(answer);
            }
        });
        // The records are written while the server is away, then the kiosk starts again.
        var offline = new SupabaseService(URI.create("http://127.0.0.1:9"), "test", "kiosk@example.invalid", "test", folder);
        offline.stopWriter();
        for (String app : new String[] {"good", "bad", "good"}) offline.addClassUsage("A", app, "web:a", name, "1", "s");
        server.start();
        var service = new SupabaseService(URI.create("http://127.0.0.1:" + server.getAddress().getPort()),
                "test", "kiosk@example.invalid", "test", folder);
        try {
            assertEquals(name, saved.poll(10, TimeUnit.SECONDS));
            assertEquals(name, saved.poll(10, TimeUnit.SECONDS));
            Thread.sleep(300);
            assertEquals("together, then one by one", 4, calls.get());
            assertTrue(hasRejected(folder));
        } finally {
            service.stopWriter();
            server.stop(0);
        }
    }

    private static boolean hasRejected(java.nio.file.Path spool) throws java.io.IOException {
        try (var files = Files.list(spool)) {
            return files.anyMatch(path -> path.toString().endsWith(".rejected"));
        }
    }

    public void testPcIdIsStableAndDiffersByMainboard() throws Exception {
        var one = PcRegistration.pcId(java.util.List.of("GUID", "Board-1"));
        assertEquals(one, PcRegistration.pcId(java.util.List.of("guid", "BOARD-1")));
        assertFalse(one.equals(PcRegistration.pcId(java.util.List.of("GUID", "Board-2"))));
        try {
            PcRegistration.pcId(java.util.List.of("GUID", " "));
            fail("A missing part must not give an id");
        } catch (java.io.IOException expected) {
            assertTrue(expected.getMessage().startsWith("Could not read"));
        }
    }

    public void testVisitIsSavedOnceWithAddressTitleAndTime() throws Exception {
        var folder = Files.createTempDirectory("kiosk-visit-test");
        // Nothing listens on this port, so the events stay in the folder.
        var service = new SupabaseService(URI.create("http://127.0.0.1:9"), "test", "kiosk@example.invalid", "test", folder);
        try {
            service.logClassVisit("PC-1", "example.org", "OPENED", "https://example.org/a", "A page", 5000L, "A", "1", "One", "s");
            service.logClassVisit("PC-1", "example.org", "BLOCKED", null, null, 6000L, "A", "1", "One", "s");
        } finally {
            service.stopWriter();
        }
        var kinds = new java.util.ArrayList<String>();
        try (var files = Files.list(folder)) {
            for (var path : files.sorted().toList()) {
                JsonNode event = new ObjectMapper().readTree(path.toFile());
                JsonNode fields = event.path("fields");
                boolean opened = fields.path("timestamp").asLong() == 5000L;
                kinds.add((opened ? "opened " : "blocked ") + event.path("kind").asText());
                assertEquals("web:example.org", fields.path("process_name").asText());
                assertEquals(opened ? "https://example.org/a" : "", fields.path("page_url").asText());
                assertEquals(opened ? "A page" : "", fields.path("page_title").asText());
                Files.delete(path);
            }
        }
        Files.deleteIfExists(folder);
        java.util.Collections.sort(kinds);
        assertEquals(java.util.List.of("blocked activity", "opened usage"), kinds);
    }

    public void testRecordsAreCollectedAndSentTogether() throws Exception {
        var folder = Files.createTempDirectory("kiosk-batch-test");
        var sizes = new LinkedBlockingQueue<Integer>();
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/auth/v1/token", exchange -> {
            byte[] response = "{\"access_token\":\"token\",\"expires_in\":3600}".getBytes(StandardCharsets.UTF_8);
            try (exchange) {
                exchange.sendResponseHeaders(200, response.length);
                exchange.getResponseBody().write(response);
            }
        });
        server.createContext("/rest/v1/rpc/record_kiosk_events", exchange -> {
            try (exchange) {
                sizes.add(new ObjectMapper().readTree(exchange.getRequestBody()).path("p_events").size());
                exchange.sendResponseHeaders(204, -1);
            }
        });
        server.start();
        var service = new SupabaseService(URI.create("http://127.0.0.1:" + server.getAddress().getPort()),
                "test", "kiosk@example.invalid", "test", folder);
        try {
            Thread.sleep(500);
            for (int i = 0; i < 40; i++) service.logActivity("PC-1", "Notepad", "notepad.exe", "OPENED");
            assertNull("nothing is sent one by one", sizes.poll(2, TimeUnit.SECONDS));
            service.sendNow();
            assertEquals(Integer.valueOf(32), sizes.poll(8, TimeUnit.SECONDS));
            assertEquals(Integer.valueOf(8), sizes.poll(8, TimeUnit.SECONDS));
            for (int i = 0; i < 100 && directoryHasEntries(folder); i++) Thread.sleep(50);
        } finally {
            service.stopWriter();
            server.stop(0);
        }
        assertFalse(directoryHasEntries(folder));
        Files.deleteIfExists(folder);
    }

    public void testDiskQueueReplaysSameEventAfterRestart() throws Exception {
        var folder = Files.createTempDirectory("kiosk-offline-test");
        var received = new LinkedBlockingQueue<JsonNode>();
        var online = new AtomicBoolean();
        var json = new ObjectMapper();
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/auth/v1/token", exchange -> {
            byte[] response = "{\"access_token\":\"token\",\"expires_in\":3600}".getBytes(StandardCharsets.UTF_8);
            try (exchange) {
                exchange.sendResponseHeaders(200, response.length);
                exchange.getResponseBody().write(response);
            }
        });
        server.createContext("/rest/v1/rpc/record_kiosk_events", exchange -> {
            try (exchange) {
                received.add(json.readTree(exchange.getRequestBody()).path("p_events").get(0));
                exchange.sendResponseHeaders(online.get() ? 204 : 503, -1);
            }
        });
        server.start();
        var url = URI.create("http://127.0.0.1:" + server.getAddress().getPort());
        SupabaseService service = null;
        try {
            service = new SupabaseService(url, "test", "kiosk@example.invalid", "test", folder);
            service.logActivity("PC-1", "Notepad", "notepad.exe", "OPENED");
            service.sendNow();
            JsonNode original = received.poll(8, TimeUnit.SECONDS);
            assertNotNull(original);
            service.stopWriter();
            received.clear();
            online.set(true);
            service = new SupabaseService(url, "test", "kiosk@example.invalid", "test", folder);
            assertEquals(original, received.poll(8, TimeUnit.SECONDS));
            long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
            while (directoryHasEntries(folder) && System.nanoTime() < deadline) Thread.sleep(30);
            assertFalse(directoryHasEntries(folder));
        } finally {
            if (service != null) service.stopWriter();
            server.stop(0);
            try (var files = Files.list(folder)) {
                for (var path : files.toList()) Files.deleteIfExists(path);
            }
            Files.deleteIfExists(folder);
        }
    }

    private boolean directoryHasEntries(java.nio.file.Path path) throws java.io.IOException {
        try (var files = Files.list(path)) {
            return files.findAny().isPresent();
        }
    }

    public void testQueueRetriesAndPreservesEventIdentity() throws Exception {
        ObjectMapper json = new ObjectMapper();
        BlockingQueue<JsonNode> received = new LinkedBlockingQueue<>();
        BlockingQueue<String> tokens = new LinkedBlockingQueue<>();
        AtomicInteger writes = new AtomicInteger();
        AtomicInteger signIns = new AtomicInteger();
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/auth/v1/token", exchange -> {
            byte[] result = ("{\"access_token\":\"test-token-" + signIns.incrementAndGet()
                    + "\",\"expires_in\":3600}").getBytes(StandardCharsets.UTF_8);
            try (exchange) {
                exchange.sendResponseHeaders(200, result.length);
                exchange.getResponseBody().write(result);
            }
        });
        server.createContext("/rest/v1/rpc/record_kiosk_events", exchange -> {
            try (exchange) {
                int write = writes.incrementAndGet();
                tokens.add(exchange.getRequestHeaders().getFirst("Authorization"));
                if (!"return=minimal".equals(exchange.getRequestHeaders().getFirst("Prefer"))) {
                    exchange.sendResponseHeaders(400, -1);
                    return;
                }
                received.add(json.readTree(exchange.getRequestBody()).path("p_events"));
                exchange.sendResponseHeaders(write == 1 ? 503 : write == 2 ? 401 : 204, -1);
            }
        });
        server.start();
        try {
            SupabaseService service = new SupabaseService(
                    URI.create("http://127.0.0.1:" + server.getAddress().getPort()),
                    "sb_publishable_test", "kiosk@example.invalid", "test-password");
            service.beginStudentSession("005", "S-001");
            service.logActivity("PC-1", "Edge", "msedge.exe", "BLOCKED");
            service.logActivity("PC-1", "Notepad", "notepad.exe", "OPENED");
            service.addUsageLog("005", "Notepad", "notepad.exe", "Test Student", "S-001");

            JsonNode batch = received.poll(10, TimeUnit.SECONDS);
            assertNotNull(batch);
            assertEquals(3, batch.size());
            JsonNode blocked = batch.get(0).path("fields");
            assertEquals("BLOCKED", blocked.path("action").asText());
            assertEquals("PC-1", blocked.path("pc_name").asText());
            assertEquals("005", blocked.path("class_code").asText());
            assertEquals("S-001", blocked.path("student_id").asText());
            assertTrue(blocked.path("timestamp").asLong() > 0);
            assertEquals(batch, received.poll(10, TimeUnit.SECONDS));
            assertEquals(batch, received.poll(10, TimeUnit.SECONDS));
            JsonNode opened = batch.get(1).path("fields");
            assertEquals("OPENED", opened.path("action").asText());
            assertFalse(blocked.path("id").equals(opened.path("id")));
            JsonNode usage = batch.get(2).path("fields");
            assertEquals("005", usage.path("class_code").asText());
            assertEquals("Opened Notepad", usage.path("student_log").asText());
            assertEquals("Test Student", usage.path("student_name").asText());
            assertEquals("S-001", usage.path("student_id").asText());
            assertEquals("Bearer test-token-1", tokens.poll());
            assertEquals("Bearer test-token-1", tokens.poll());
            assertEquals("Bearer test-token-2", tokens.poll());
            assertEquals(2, signIns.get());
        } finally {
            server.stop(0);
        }
    }
}
