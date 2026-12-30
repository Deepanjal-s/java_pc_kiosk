// A harmless window for kiosk tests. It is NOT Microsoft Office: only the file name matches, so the kiosk's rule can be tried.
using System;
using System.Drawing;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("Kiosk test stand-in (not Microsoft Office)")]
[assembly: AssemblyProduct("Kiosk test stand-in")]

static class StandIn
{
    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();
        string name = System.IO.Path.GetFileName(Application.ExecutablePath);
        var form = new Form { Text = "TEST stand-in: " + name, ClientSize = new Size(460, 160), StartPosition = FormStartPosition.CenterScreen };
        form.Controls.Add(new Label { Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleCenter, Font = new Font("Segoe UI", 12),
            Text = "Kiosk test stand-in\nNot Microsoft Office. It does nothing and saves nothing.\n" + name });
        Application.Run(form);
    }
}
