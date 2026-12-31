import java.awt.*; import java.nio.file.*; import java.util.*; import java.util.List; import javax.swing.*;
/** Sits in the running kiosk of the test like a screen reader. Types into its fields, presses its buttons, writes down its words. */
public class Drive { static final Path D = Path.of("/srv/school/drive");
  static void walk(Container c, List<Component> out) { for (Component x : c.getComponents()) { out.add(x); if (x instanceof Container k) walk(k, out); } }
  static List<Component> all() { List<Component> l = new ArrayList<>(); for (Frame f : Frame.getFrames()) walk(f, l); return l; }
  static void type(String label, String v) { for (Component c : all()) if (c instanceof JLabel l && l.getText() != null && l.getText().startsWith(label) && l.getLabelFor() instanceof JTextField t) { t.setText(v); return; } throw new RuntimeException("no field " + label); }
  static void press(String text) { for (Component c : all()) if (c instanceof AbstractButton b && text.equals(b.getText())) { b.doClick(); return; } throw new RuntimeException("no button " + text); }
  public Drive() { new javax.swing.Timer(300, e -> { try {
      StringBuilder b = new StringBuilder(); for (Frame f : Frame.getFrames()) b.append("TITLE ").append(f.getTitle()).append('\n'); for (Component c : all()) if (c instanceof JLabel l && l.isShowing()) b.append(l.getText()).append('\n');
      Files.writeString(D.resolve("window"), b); Path c = D.resolve("cmd"); if (!Files.exists(c)) return; String[] w = Files.readString(c).strip().split(" "); Files.delete(c);
      switch (w[0]) { case "pin" -> { press("Class PIN"); type("Admission", w[1]); type("Registered", w[2]); type("Class PIN", w[3]); }
        case "set" -> { press("Set my password"); type("Admission", w[1]); type("Registered", w[2]); type("Class PIN", w[3]); type("New password", w[4]); type("New password again", w[4]); for (Component x : all()) if (x instanceof JLabel l && "New password".equals(l.getText()) && l.getLabelFor() instanceof JTextField t) t.setText(w[4]); }
        case "own" -> { press("My password"); type("Admission", w[1]); type("Password", w[2]); } }
      press("Sign in");
    } catch (Exception x) { System.err.println("DRIVE " + x); } }).start(); } }
