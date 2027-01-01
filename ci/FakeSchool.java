import com.sun.net.httpserver.*; import java.net.*; import java.nio.file.*; import java.security.*; import java.util.regex.*; import javax.net.ssl.*;
/** Stand-in for the school's server, only on this machine: keeps one PC per number and writes down each registration, each try to join a class and each record. One class is open, its code is 1A2B3C4D. */
class FakeSchool { static final java.util.Map<String, String[]> PCS = new java.util.TreeMap<>(); static int joins = 0;
  static String f(String b, String n) { Matcher m = Pattern.compile("\"" + n + "\"\\s*:\\s*\"([^\"]*)\"").matcher(b); return m.find() ? m.group(1) : ""; }
  static void add(Path f, String line) throws java.io.IOException { Files.writeString(f, line + "\n", StandardOpenOption.CREATE, StandardOpenOption.APPEND); }
  public static void main(String[] a) throws Exception {
  Path dir = Path.of(a[0]); char[] pw = "changeit".toCharArray(); KeyStore ks = KeyStore.getInstance("PKCS12"); try (var in = Files.newInputStream(dir.resolve("key.p12"))) { ks.load(in, pw); }
  var kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()); kmf.init(ks, pw); var ssl = SSLContext.getInstance("TLS"); ssl.init(kmf.getKeyManagers(), null, null);
  PCS.put("7", new String[] {"another computer", ""});
  var server = HttpsServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 443), 0); server.setHttpsConfigurator(new HttpsConfigurator(ssl));
  server.createContext("/", x -> { String path = x.getRequestURI().getPath(), b = new String(x.getRequestBody().readAllBytes()), out = "null";
    synchronized (PCS) { if (path.endsWith("kiosk_register_pc")) { String n = f(b, "p_number"), id = f(b, "p_pc_id"); String[] had = PCS.get(n);
        if (had != null && !had[0].equals(id)) out = "{\"error\":\"PC " + n + " is already registered from another computer.\"}";
        else { PCS.put(n, new String[] {id, f(b, "p_key")}); out = "{\"pc_name\":\"" + n + "\",\"again\":" + (had != null) + "}"; }
        StringBuilder s = new StringBuilder(); PCS.forEach((k, v) -> s.append(k + " " + v[0] + " " + v[1] + "\n")); Files.writeString(dir.resolve("pcs.txt"), s); }
      else { String k = x.getRequestHeaders().getFirst("x-kiosk-key"), pc = PCS.entrySet().stream().filter(e -> !e.getValue()[1].isEmpty() && e.getValue()[1].equals(k)).map(java.util.Map.Entry::getKey).findFirst().orElse("");
        if (path.endsWith("kiosk_pc_seen")) { add(dir.resolve("seen.txt"), "" + !pc.isEmpty()); out = "{\"registered\":" + !pc.isEmpty() + "}"; }
        else if (path.endsWith("kiosk_join_pc")) { String code = f(b, "p_class"); boolean join = b.matches("(?s).*\"p_join\"\\s*:\\s*true.*"), wait = Files.exists(dir.resolve("class-not-started")); add(dir.resolve("joins.txt"), code + " " + (join ? "join" : "check"));
          out = pc.isEmpty() ? "{\"error\":\"This PC is not registered.\"}" : !code.equals("1A2B3C4D") ? "{\"error\":\"This class code is not right. There is no class with this code.\"}" : !join || wait ? "{\"waiting\":" + wait + ",\"class_name\":\"8 A\"}"
            : "{\"student_session\":\"s" + ++joins + "\",\"class_code\":\"c1\",\"class_name\":\"8 A\",\"name\":\"PC " + pc + "\",\"admission_number\":\"PC " + pc + "\"}"; }
        else if (path.endsWith("kiosk_heartbeat")) out = "{\"active\":true,\"version\":1,\"mode\":\"BLOCKLIST\",\"blocked\":[],\"lease_seconds\":300}";
        else if (path.endsWith("kiosk_device_website_rules")) out = "[]";
        else if (path.endsWith("record_kiosk_events")) add(dir.resolve("events.txt"), b); } }
    byte[] o = out.getBytes(); x.sendResponseHeaders(200, o.length); x.getResponseBody().write(o); x.close(); });
  server.start(); System.out.println("ready"); } }
