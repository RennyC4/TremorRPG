using System;
using System.Diagnostics;
using System.Drawing;
using System.Windows.Forms;

namespace TremorLauncher
{
    internal sealed class SettingsForm : Form
    {
        readonly CheckBox chkClose = new CheckBox();
        readonly TextBox txtArgs = new TextBox();
        readonly string dir;

        public bool UninstallRequested;

        public SettingsForm(Settings s, string installDir)
        {
            dir = installDir;
            Text = "Launcher settings";
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterParent;
            AutoScaleMode = AutoScaleMode.Dpi;
            Font = new Font("Segoe UI", 9f);
            ClientSize = new Size(480, 250);

            var grid = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, Padding = new Padding(14) };
            grid.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            grid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));

            grid.Controls.Add(new Label { Text = "Game folder:", AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(0, 8, 8, 8) }, 0, 0);
            var folderRow = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false };
            folderRow.Controls.Add(new Label { Text = dir ?? "", AutoSize = true, MaximumSize = new Size(250, 0), Margin = new Padding(0, 8, 8, 0) });
            var open = new Button { Text = "Open", AutoSize = true };
            open.Click += (o, e) => { try { Process.Start("explorer.exe", "\"" + dir + "\""); } catch { } };
            folderRow.Controls.Add(open);
            grid.Controls.Add(folderRow, 1, 0);

            grid.Controls.Add(new Label { Text = "Game arguments:", AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(0, 8, 8, 8) }, 0, 1);
            txtArgs.Text = s.extraArgs ?? "";
            txtArgs.Dock = DockStyle.Fill;
            grid.Controls.Add(txtArgs, 1, 1);

            chkClose.Text = "Close the launcher when the game starts";
            chkClose.Checked = s.closeOnPlay;
            chkClose.AutoSize = true;
            grid.Controls.Add(chkClose, 1, 2);

            var un = new Button { Text = "Uninstall Tremor RPG…", AutoSize = true, Margin = new Padding(0, 14, 0, 0) };
            un.Click += (o, e) => { UninstallRequested = true; DialogResult = DialogResult.OK; };
            grid.Controls.Add(un, 1, 3);

            var buttons = new FlowLayoutPanel { Dock = DockStyle.Bottom, FlowDirection = FlowDirection.RightToLeft, Height = 44, Padding = new Padding(10) };
            var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel, AutoSize = true };
            var ok = new Button { Text = "OK", DialogResult = DialogResult.OK, AutoSize = true };
            buttons.Controls.Add(cancel);
            buttons.Controls.Add(ok);
            AcceptButton = ok;
            CancelButton = cancel;

            Controls.Add(grid);
            Controls.Add(buttons);
        }

        public void Apply(Settings s)
        {
            s.closeOnPlay = chkClose.Checked;
            s.extraArgs = txtArgs.Text.Trim();
        }
    }
}
