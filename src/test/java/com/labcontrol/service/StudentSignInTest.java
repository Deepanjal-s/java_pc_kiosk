package com.labcontrol.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpServer;
import junit.framework.TestCase;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.concurrent.LinkedBlockingQueue;

public class StudentSignInTest extends TestCase {
    private static String error(String answer) throws Exception {
        try {
            return "token " + StudentSignIn.token(new ObjectMapper().readTree(answer));
        } catch (IOException e) {
            return e.getMessage();
        }
    }

    public void testAnswersOfTheServer() throws Exception {
        assertEquals("token abc", error("{\"success\":true,\"token\":\"abc\"}"));
        assertTrue(error("{\"success\":false}").startsWith("Those details didn't work"));
        assertTrue(error("{\"success\":false,\"locked\":true}").startsWith("Too many tries"));
        assertTrue(error("{\"success\":false,\"weak_password\":true}").startsWith("Use 8 to 72"));
        assertTrue(error("null").startsWith("Those details didn't work"));
    }

    public void testPhoneIsSentAsFullNumber() throws Exception {
        for (String typed : new String[] {"9876543210", "09876543210", "919876543210", "+91 98765-43210", " 98765 43210 "}) {
            assertEquals("+919876543210", StudentSignIn.fullPhone(typed));
        }
        for (String typed : new String[] {"", "12345", "98765 43210 / 98765 43211", "phone"}) {
            try {
                fail("Accepted " + StudentSignIn.fullPhone(typed));
            } catch (IOException expected) {
                assertEquals("Enter one valid registered phone number.", expected.getMessage());
            }
        }
    }

    public void testUsesTheFunctionsOfLevelUp() throws Exception {
        var calls = new LinkedBlockingQueue<String>();
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/rest/v1/rpc/", exchange -> {
            calls.add(exchange.getRequestURI().getPath().substring("/rest/v1/rpc/".length()) + " "
                    + new java.util.TreeMap<>(new ObjectMapper().readValue(exchange.getRequestBody(), java.util.Map.class)));
            byte[] answer = "{\"success\":true,\"token\":\"t\"}".getBytes(StandardCharsets.UTF_8);
            try (exchange) {
                exchange.sendResponseHeaders(200, answer.length);
                exchange.getResponseBody().write(answer);
            }
        });
        server.start();
        var folder = Files.createTempDirectory("kiosk-sign-in-test");
        var service = new SupabaseService(URI.create("http://127.0.0.1:" + server.getAddress().getPort()), "test",
                folder.resolve("pc.properties"), folder);
        try {
            var signIn = new StudentSignIn(service);
            assertEquals("t", signIn.withClassPin(" T1 ", "9876543210", "123456"));
            assertEquals("t", signIn.withPassword("T1", " my pass "));
            assertEquals("t", signIn.setPassword("T1", "9876543210", "123456", "a new pass"));
            assertEquals("verify_student_class_pin {admission_no=T1, class_pin=123456, phone=+919876543210}", calls.take());
            assertEquals("verify_student_password {admission_no=T1, password= my pass }", calls.take());
            assertEquals("set_student_password {admission_no=T1, class_pin=123456, new_password=a new pass, phone=+919876543210}",
                    calls.take());
        } finally {
            service.stopWriter();
            server.stop(0);
        }
        try (var files = Files.list(folder)) {
            assertEquals("Nothing of the sign-in is saved", 0, files.count());
        }
    }
}
