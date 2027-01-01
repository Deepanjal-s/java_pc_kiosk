import com.sun.net.httpserver.*; import java.net.*; import java.nio.file.*; import java.security.*; import java.util.regex.*; import javax.net.ssl.*;
/** Stand-in for the school's server, only on this machine: keeps one PC per number and writes down each registration. */
class FakeSchool { static final java.util.Map<String, String[]> PCS = new java.util.TreeMap<>();
  static String f(String b, String n) { Matcher m = Pattern.compile("\"" + n + "\"\\s*:\\s*\"([^\"]*)\"").matcher(b); return m.find() ? m.group(1) : ""; }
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
      else if (path.endsWith("kiosk_pc_seen")) { String k = x.getRequestHeaders().getFirst("x-kiosk-key"); boolean ok = PCS.values().stream().anyMatch(v -> v[1].equals(k)); Files.writeString(dir.resolve("seen.txt"), ok + "\n", StandardOpenOption.CREATE, StandardOpenOption.APPEND); out = "{\"registered\":" + ok + "}"; } }
    if (path.endsWith("kiosk_join_pc")) { String k = x.getRequestHeaders().getFirst("x-kiosk-key"); boolean pc, wait = Files.exists(dir.resolve("class-not-started")); synchronized (PCS) { pc = PCS.values().stream().anyMatch(v -> v[1].equals(k)); } out = !pc ? "{\"error\":\"This PC is not registered.\"}" : !f(b, "p_class").equals("1A2B3C4D") ? "{\"error\":\"This class code is not right.\"}" : wait || !b.matches("(?s).*\"p_join\"\\s*:\\s*true.*") ? "{\"waiting\":" + wait + ",\"class_name\":\"8 A\"}" : "{\"student_session\":\"s1\",\"class_code\":\"c1\",\"class_name\":\"8 A\",\"name\":\"PC 2\",\"admission_number\":\"PC 2\"}"; }
    byte[] o = out.getBytes(); x.sendResponseHeaders(200, o.length); x.getResponseBody().write(o); x.close(); });
  server.start(); System.out.println("ready"); } }
