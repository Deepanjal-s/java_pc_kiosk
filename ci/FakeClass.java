import com.sun.net.httpserver.*; import java.io.*; import java.net.*; import java.nio.file.*; import java.security.*; import javax.net.ssl.*;
/** Stand-in for the class service, only on this machine. Rules come from rule.json, every request goes to requests.txt. */
class FakeClass { public static void main(String[] a) throws Exception {
  Path dir = Path.of(a[0]); char[] pw = "changeit".toCharArray(); KeyStore ks = KeyStore.getInstance("PKCS12"); try (var in = Files.newInputStream(dir.resolve("key.p12"))) { ks.load(in, pw); }
  var kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()); kmf.init(ks, pw); var ssl = SSLContext.getInstance("TLS"); ssl.init(kmf.getKeyManagers(), null, null);
  var server = HttpsServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 8443), 0); server.setHttpsConfigurator(new HttpsConfigurator(ssl));
  server.createContext("/", x -> { String path = x.getRequestURI().getPath(), body = new String(x.getRequestBody().readAllBytes()), answer = "null";
    if (path.startsWith("/auth/")) answer = "{\"access_token\":\"t\",\"expires_in\":3600}";
    else { synchronized (server) { Files.writeString(dir.resolve("requests.txt"), path + " " + body + "\n", StandardOpenOption.CREATE, StandardOpenOption.APPEND); }
      if (path.endsWith("kiosk_join_class")) answer = "{\"student_session\":\"s1\",\"class_code\":\"c1\"}";
      else if (path.endsWith("kiosk_heartbeat")) answer = Files.readString(dir.resolve("rule.json")); }
    byte[] out = answer.getBytes(); x.getResponseHeaders().add("Content-Type", "application/json"); x.sendResponseHeaders(200, out.length); x.getResponseBody().write(out); x.close(); });
  server.start(); System.out.println("ready"); } }
