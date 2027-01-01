import com.sun.net.httpserver.*; import java.net.*; import java.nio.file.*; import java.security.*; import java.util.regex.*; import javax.net.ssl.*;
/** Stand-in for the school's server with one open class and one made-up student, only on this machine. Every call goes to calls.txt, every record to events.txt. */
class Classroom { static String pcKey = "", pcNumber = "", password = ""; static int joins = 0;
  static String f(String b, String n) { Matcher m = Pattern.compile("\"" + n + "\"\\s*:\\s*\"([^\"]*)\"").matcher(b); return m.find() ? m.group(1) : ""; }
  static void add(Path f, String line) throws Exception { Files.writeString(f, line + "\n", StandardOpenOption.CREATE, StandardOpenOption.APPEND); }
  public static void main(String[] a) throws Exception {
  Path dir = Path.of(a[0]); char[] pw = "changeit".toCharArray(); KeyStore ks = KeyStore.getInstance("PKCS12"); try (var in = Files.newInputStream(dir.resolve("key.p12"))) { ks.load(in, pw); }
  var kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()); kmf.init(ks, pw); var ssl = SSLContext.getInstance("TLS"); ssl.init(kmf.getKeyManagers(), null, null);
  var server = HttpsServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 443), 0); server.setHttpsConfigurator(new HttpsConfigurator(ssl));
  server.createContext("/", x -> { String b = new String(x.getRequestBody().readAllBytes()), op = x.getRequestURI().getPath().replaceAll(".*/", ""), out = "null"; int code = 200;
    try { synchronized (server) { add(dir.resolve("calls.txt"), System.currentTimeMillis() / 1000 + " " + op);
      boolean pc = !pcKey.isEmpty() && pcKey.equals(x.getRequestHeaders().getFirst("x-kiosk-key")), who = f(b, "admission_no").equals("S-1"), pin = who && f(b, "phone").equals("+919876543210") && f(b, "class_pin").equals("246810");
      String yes = "{\"success\":true,\"token\":\"made-up\"}", no = "{\"success\":false}";
      switch (op) {
        case "kiosk_register_pc" -> { pcKey = f(b, "p_key"); pcNumber = f(b, "p_number"); out = "{\"pc_name\":\"" + f(b, "p_number") + "\",\"again\":false}"; }
        case "kiosk_pc_seen" -> out = "{\"registered\":" + pc + "}";
        case "verify_student_class_pin" -> out = pin ? yes : no;
        case "set_student_password" -> { if (pin) password = f(b, "new_password"); out = pin ? yes : no; }
        case "verify_student_password" -> out = who && !password.isEmpty() && f(b, "password").equals(password) ? yes : no;
        case "kiosk_join_student" -> out = pc && f(b, "p_token").equals("made-up") ? "{\"student_session\":\"s" + ++joins + "\",\"class_code\":\"c1\",\"admission_number\":\"S-1\",\"name\":\"Asha Test\"}" : "{\"error\":\"not allowed\"}";
        // The silent kiosk: the PC itself joins, and every time it is let in goes to joined.txt.
        case "kiosk_join_pc" -> { boolean wait = Files.exists(dir.resolve("class-not-started")) || Files.exists(dir.resolve("class-over")); String name = "PC " + pcNumber;
          if (!pc) out = "{\"error\":\"This PC is not registered.\"}"; else if (!f(b, "p_class").equals("1A2B3C4D")) out = "{\"error\":\"This class code is not right.\"}";
          else if (wait || !b.matches("(?s).*\"p_join\"\\s*:\\s*true.*")) out = "{\"waiting\":" + wait + ",\"class_name\":\"8 A\"}";
          else { add(dir.resolve("joined.txt"), name); out = "{\"student_session\":\"s" + ++joins + "\",\"class_code\":\"c1\",\"class_name\":\"8 A\",\"name\":\"" + name + "\",\"admission_number\":\"" + name + "\"}"; } }
        case "kiosk_heartbeat" -> out = "{\"active\":" + !Files.exists(dir.resolve("class-over")) + ",\"version\":1,\"mode\":\"BLOCKLIST\",\"blocked\":[\"chrome.exe\",\"firefox.exe\"" + (Files.exists(dir.resolve("edge-allowed")) ? "" : ",\"msedge.exe\"") + "],\"lease_seconds\":300}";
        case "kiosk_device_website_rules" -> out = "[{\"domain\":\"blocked.test\",\"blocked\":true}]";
        case "record_kiosk_events" -> { if (pc) add(dir.resolve("events.txt"), b); else code = 401; }
        default -> { } } } } catch (Exception e) { code = 500; System.err.println(e); }
    byte[] o = out.getBytes(); x.getResponseHeaders().add("Content-Type", "application/json"); x.sendResponseHeaders(code, o.length); x.getResponseBody().write(o); x.close(); });
  server.start();
  // Three made-up web sites. Who asked for which page goes to web.txt.
  var web = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 80), 0);
  web.createContext("/", x -> { String page = x.getRequestHeaders().getFirst("Host") + x.getRequestURI(); synchronized (web) { try { add(dir.resolve("web.txt"), page); } catch (Exception e) { System.err.println(e); } }
    byte[] o = ("<!doctype html><title>Page " + x.getRequestURI().getPath() + "</title>ok").getBytes(); x.getResponseHeaders().add("Content-Type", "text/html"); x.sendResponseHeaders(200, o.length); x.getResponseBody().write(o); x.close(); });
  web.start(); System.out.println("ready"); } }
