package com.labcontrol.service;

import com.fasterxml.jackson.databind.JsonNode;

import java.io.IOException;
import java.util.Map;

/**
 * The student sign-in of LevelUp and HTML Studio, without SSO: class PIN or own password. Each way returns the
 * student's session token. The token, the PIN, the phone and the password are never saved or logged.
 */
public final class StudentSignIn {
    private static final String REJECTED = "Those details didn't work. Check them, or ask your teacher.";
    private static final String WEAK = "Use 8 to 72 characters, and not your admission number or phone number.";

    private final SupabaseService service;

    public StudentSignIn(SupabaseService service) {
        this.service = service;
    }

    public String withClassPin(String admission, String phone, String classPin) throws IOException, InterruptedException {
        return token(service.publicCall("verify_student_class_pin", Map.of("admission_no", admission(admission),
                "phone", fullPhone(phone), "class_pin", classPin(classPin))));
    }

    public String withPassword(String admission, String password) throws IOException, InterruptedException {
        if (password.isBlank()) throw new IOException("Enter your password.");
        return token(service.publicCall("verify_student_password", Map.of("admission_no", admission(admission),
                "password", password)));
    }

    /** Sets the first or a new password. It needs the class PIN, like in LevelUp. */
    public String setPassword(String admission, String phone, String classPin, String password)
            throws IOException, InterruptedException {
        if (password.isBlank()) throw new IOException(WEAK);
        return token(service.publicCall("set_student_password", Map.of("admission_no", admission(admission),
                "phone", fullPhone(phone), "class_pin", classPin(classPin), "new_password", password)));
    }

    /** Ends the student's session on the server. If this fails, it ends by itself after 8 hours. */
    public void end(String token) throws InterruptedException {
        try {
            service.publicCall("student_sign_out", Map.of("session_token", token));
        } catch (IOException e) {
            System.err.println("The student session could not be ended. It ends by itself.");
        }
    }

    static String token(JsonNode answer) throws IOException {
        if (answer.path("locked").asBoolean()) throw new IOException("Too many tries. Wait 15 minutes and try again.");
        if (answer.path("weak_password").asBoolean()) throw new IOException(WEAK);
        String token = answer.path("token").asText();
        if (!answer.path("success").asBoolean() || token.isBlank()) throw new IOException(REJECTED);
        return token;
    }

    private static String admission(String typed) throws IOException {
        if (typed.isBlank() || typed.length() > 128) throw new IOException("Enter your admission number.");
        return typed.strip();
    }

    private static String classPin(String typed) throws IOException {
        if (typed.isBlank() || typed.length() > 20) throw new IOException("Enter the class PIN from your teacher.");
        return typed.strip();
    }

    /** The database compares full numbers. Ten digits are an Indian mobile number, as in LevelUp. */
    static String fullPhone(String typed) throws IOException {
        String value = typed.strip(), digits = value.replaceAll("\\D", "");
        if (value.matches("\\+?[\\d ()-]+")) {
            if (value.startsWith("+") && digits.matches("[1-9]\\d{7,14}")) return "+" + digits;
            if (digits.matches("(0|91)?[6-9]\\d{9}")) return "+91" + digits.substring(digits.length() - 10);
        }
        throw new IOException("Enter one valid registered phone number.");
    }
}
