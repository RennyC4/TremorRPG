using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using WinTimer = System.Windows.Forms.Timer;

namespace TremorLauncher
{
    internal sealed class MainForm : Form
    {
        static readonly Color Bg = Color.FromArgb(24, 26, 32);
        static readonly Color Panel2 = Color.FromArgb(33, 36, 45);
        static readonly Color Fg = Color.FromArgb(230, 232, 238);
        static readonly Color Dim = Color.FromArgb(140, 146, 160);
        static readonly Color Accent = Color.FromArgb(70, 150, 90);

        readonly Settings S = Settings.Load();
        readonly Updater U = new Updater();
        readonly Progress P = new Progress();
        readonly WinTimer tick = new WinTimer { Interval = 200 };
        readonly CancellationTokenSource cts = new CancellationTokenSource();
        readonly string[] args;

        string installDir;
        Manifest manifest;
        bool busy;
        bool canPlay;

        // speed estimate
        long lastBytes;
        DateTime lastTime = DateTime.UtcNow;
        double speed;

        // controls
        Label lblStatus, lblDetail, lblVersion;
        ProgressBar bar;
        TextBox txtNotes, txtDir;
        Button btnPlay, btnVerify, btnSettings, btnBrowse, btnInstall;
        CheckBox chkDesktop;
        TableLayoutPanel pnlInstall;

        public MainForm(string[] a)
        {
            args = a ?? new string[0];
            BuildUi();
            Shown += async (s, e) => await GuardAsync(StartupAsync);
            FormClosing += (s, e) => cts.Cancel();
            tick.Tick += (s, e) => OnTick();
            tick.Start();
        }

        // ===================== UI =====================

        void BuildUi()
        {
            Text = Cfg.AppName + " Launcher";
            AutoScaleMode = AutoScaleMode.Dpi;
            Font = new Font("Segoe UI", 9f);
            BackColor = Bg;
            ForeColor = Fg;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(780, 520);

            var root = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 5, Padding = new Padding(18, 14, 18, 14) };
            root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            root.RowStyles.Add(new RowStyle(SizeType.AutoSize));

            root.Controls.Add(new Label
            {
                Text = "TREMOR RPG",
                Font = new Font("Segoe UI Semibold", 22f),
                AutoSize = true,
                ForeColor = Fg,
                Margin = new Padding(0, 0, 0, 8)
            }, 0, 0);

            // first-run install panel
            pnlInstall = new TableLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, ColumnCount = 3, RowCount = 2, Visible = false, Margin = new Padding(0, 0, 0, 10), BackColor = Panel2, Padding = new Padding(10) };
            pnlInstall.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            pnlInstall.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            pnlInstall.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            pnlInstall.Controls.Add(new Label { Text = "Install to:", AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(0, 6, 8, 6) }, 0, 0);
            txtDir = new TextBox { Dock = DockStyle.Fill, Text = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TremorRPG") };
            pnlInstall.Controls.Add(txtDir, 1, 0);
            btnBrowse = MakeButton("Browse…", false);
            btnBrowse.Click += (s, e) => BrowseForFolder();
            pnlInstall.Controls.Add(btnBrowse, 2, 0);
            chkDesktop = new CheckBox { Text = "Create a desktop shortcut", Checked = true, AutoSize = true, ForeColor = Fg };
            pnlInstall.Controls.Add(chkDesktop, 1, 1);
            btnInstall = MakeButton("Install", true);
            btnInstall.Click += async (s, e) => await GuardAsync(InstallAsync);
            pnlInstall.Controls.Add(btnInstall, 2, 1);
            root.Controls.Add(pnlInstall, 0, 1);

            txtNotes = new TextBox
            {
                Multiline = true,
                ReadOnly = true,
                ScrollBars = ScrollBars.Vertical,
                Dock = DockStyle.Fill,
                BorderStyle = BorderStyle.None,
                BackColor = Panel2,
                ForeColor = Fg,
                Font = new Font("Segoe UI", 9.5f),
                Text = "Loading news…"
            };
            root.Controls.Add(txtNotes, 0, 2);

            var status = new TableLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, ColumnCount = 1, RowCount = 3, Margin = new Padding(0, 10, 0, 0) };
            lblStatus = new Label { AutoSize = true, Text = "Starting…", ForeColor = Fg, Font = new Font("Segoe UI Semibold", 10f) };
            bar = new ProgressBar { Dock = DockStyle.Top, Height = 16, Maximum = 1000, Margin = new Padding(0, 4, 0, 4) };
            lblDetail = new Label { AutoSize = true, Text = " ", ForeColor = Dim };
            status.Controls.Add(lblStatus, 0, 0);
            status.Controls.Add(bar, 0, 1);
            status.Controls.Add(lblDetail, 0, 2);
            root.Controls.Add(status, 0, 3);

            var bottom = new TableLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, ColumnCount = 2, Margin = new Padding(0, 8, 0, 0) };
            bottom.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            bottom.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            lblVersion = new Label { AutoSize = true, ForeColor = Dim, Anchor = AnchorStyles.Left, Text = "" };
            bottom.Controls.Add(lblVersion, 0, 0);
            var btns = new FlowLayoutPanel { AutoSize = true, FlowDirection = FlowDirection.LeftToRight, WrapContents = false };
            btnSettings = MakeButton("Settings", false);
            btnVerify = MakeButton("Verify Files", false);
            btnPlay = MakeButton("PLAY", true);
            btnPlay.Font = new Font("Segoe UI Semibold", 12f);
            btnPlay.MinimumSize = new Size(140, 42);
            btnSettings.Click += (s, e) => OpenSettings();
            btnVerify.Click += async (s, e) => await GuardAsync(() => UpdateAsync(true));
            btnPlay.Click += (s, e) => Play();
            btns.Controls.Add(btnSettings);
            btns.Controls.Add(btnVerify);
            btns.Controls.Add(btnPlay);
            bottom.Controls.Add(btns, 1, 0);
            root.Controls.Add(bottom, 0, 4);

            Controls.Add(root);
            RefreshButtons();
        }

        static Button MakeButton(string text, bool primary)
        {
            var b = new Button
            {
                Text = text,
                AutoSize = true,
                MinimumSize = new Size(96, 32),
                FlatStyle = FlatStyle.Flat,
                BackColor = primary ? Accent : Panel2,
                ForeColor = Color.White,
                Margin = new Padding(6, 0, 0, 0),
                UseVisualStyleBackColor = false
            };
            b.FlatAppearance.BorderSize = 0;
            return b;
        }

        void RefreshButtons()
        {
            bool installed = installDir != null;
            btnPlay.Enabled = installed && canPlay && !busy;
            btnVerify.Enabled = installed && !busy;
            btnSettings.Enabled = installed && !busy;
            btnInstall.Enabled = !busy;
            btnBrowse.Enabled = !busy;
            txtDir.Enabled = !busy;
        }

        void SetStatus(string text, string detail = " ")
        {
            lblStatus.Text = text;
            lblDetail.Text = detail;
        }

        void OnTick()
        {
            if (!busy) return;
            string phase = P.Phase;
            if (phase == "Downloading" && P.BytesTotal > 0)
            {
                long done = Interlocked.Read(ref P.BytesDone);
                long total = P.BytesTotal;
                DateTime now = DateTime.UtcNow;
                double dt = (now - lastTime).TotalSeconds;
                if (dt >= 0.5)
                {
                    double inst = Math.Max(0, (done - lastBytes) / dt);
                    speed = speed <= 0 ? inst : speed * 0.7 + inst * 0.3;
                    lastBytes = done;
                    lastTime = now;
                }
                bar.Value = (int)Math.Min(1000, done * 1000 / total);
                string eta = "";
                if (speed > 1024)
                {
                    TimeSpan left = TimeSpan.FromSeconds((total - done) / speed);
                    eta = " · " + (left.TotalHours >= 1 ? (int)left.TotalHours + "h " + left.Minutes + "m" : left.Minutes + "m " + left.Seconds + "s") + " left";
                }
                lblStatus.Text = "Downloading updates…";
                lblDetail.Text = P.FilesDone + " / " + P.FilesTotal + " files · " + FmtBytes(done) + " of " + FmtBytes(total)
                    + (speed > 0 ? " · " + FmtBytes((long)speed) + "/s" : "") + eta;
            }
            else if (phase == "Checking files" && P.FilesTotal > 0)
            {
                bar.Value = Math.Min(1000, P.FilesDone * 1000 / P.FilesTotal);
                lblStatus.Text = "Checking your game files…";
                lblDetail.Text = P.FilesDone + " / " + P.FilesTotal + " · " + P.Current;
            }
        }

        static string FmtBytes(long b)
        {
            if (b >= 1L << 30) return (b / (double)(1L << 30)).ToString("0.00") + " GB";
            if (b >= 1L << 20) return (b / (double)(1L << 20)).ToString("0.0") + " MB";
            if (b >= 1L << 10) return (b / (double)(1L << 10)).ToString("0") + " KB";
            return b + " B";
        }

        // ===================== flow =====================

        /// <summary>Runs a flow, turning unexpected exceptions into a status message instead of a crash.</summary>
        async Task GuardAsync(Func<Task> flow)
        {
            try { await flow(); }
            catch (Exception ex)
            {
                if (cts.IsCancellationRequested) return;
                busy = false;
                SetStatus("Something went wrong.", ex.Message);
                RefreshButtons();
            }
        }

        async Task StartupAsync()
        {
            installDir = Settings.ResolveInstallDir(S);

            if (args.Contains("--uninstall") && installDir != null)
            {
                await UninstallAsync();
                return;
            }

            if (installDir == null)
            {
                pnlInstall.Visible = true;
                SetStatus("Welcome! Pick a folder and press Install.");
                RefreshButtons();
                try
                {
                    manifest = await U.FetchManifestAsync(cts.Token);
                    ShowNotes();
                    lblVersion.Text = "Latest: " + manifest.version;
                }
                catch (Exception ex)
                {
                    if (cts.IsCancellationRequested) return;
                    txtNotes.Text = "Couldn't reach GitHub to load the news.\r\n" + ex.Message;
                }
                return;
            }

            await UpdateAsync(false);
        }

        async Task InstallAsync()
        {
            string dir = (txtDir.Text ?? "").Trim().Trim('"');
            if (dir.Length == 0 || !Path.IsPathRooted(dir) || Path.GetPathRoot(dir).TrimEnd('\\') == dir.TrimEnd('\\'))
            {
                MessageBox.Show(this, "Please choose a folder (not a drive root), for example " + txtDir.Text, Cfg.AppName, MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }

            try
            {
                dir = Path.GetFullPath(dir);
                Installer.Install(dir, chkDesktop.Checked);
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "Couldn't use that folder:\r\n" + ex.Message, Cfg.AppName, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            S.installDir = dir;
            S.Save();
            installDir = dir;
            pnlInstall.Visible = false;
            await UpdateAsync(true);
        }

        async Task UpdateAsync(bool fullVerify)
        {
            if (busy) return;
            busy = true;
            canPlay = false;
            RefreshButtons();
            lastBytes = 0;
            lastTime = DateTime.UtcNow;
            speed = 0;
            bar.Value = 0;
            bool touchedFiles = false;

            try
            {
                if (Updater.GameRunning(installDir))
                {
                    SetStatus("Tremor RPG is already running.", "Close the game first if you want to update or verify files.");
                    canPlay = true;
                    return;
                }

                SetStatus("Checking for updates…");
                Manifest m;
                try
                {
                    m = await U.FetchManifestAsync(cts.Token);
                }
                catch (Exception ex)
                {
                    if (cts.IsCancellationRequested) return;
                    // Offline or GitHub down: let people play what they have, if it's a complete install.
                    State st = Updater.LoadState(installDir);
                    canPlay = File.Exists(Path.Combine(installDir, Cfg.GameExe)) && !string.IsNullOrEmpty(st.version);
                    SetStatus(canPlay ? "Couldn't check for updates. You can still play." : "Couldn't reach the update server.",
                        FriendlyMessage(ex));
                    lblVersion.Text = canPlay ? "Installed: " + st.version : "";
                    return;
                }

                manifest = m;
                ShowNotes();

                // launcher self-update (only for the installed copy)
                string exeDir = Path.GetDirectoryName(Application.ExecutablePath);
                if (string.Equals(exeDir.TrimEnd('\\'), installDir.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase))
                {
                    if (await U.TrySelfUpdateAsync(cts.Token))
                    {
                        SetStatus("Launcher updated, restarting…");
                        Program.ReleaseInstance();
                        Process.Start(Application.ExecutablePath);
                        Close();
                        return;
                    }
                }

                Plan plan = await Task.Run(() => U.MakePlan(installDir, m, fullVerify, P, cts.Token), cts.Token);

                if (!plan.Empty || plan.St.version != m.version)
                {
                    touchedFiles = plan.Download.Count > 0;
                    if (plan.Download.Count > 0)
                    {
                        SetStatus("Downloading updates…", FmtBytes(plan.Bytes) + " to download");
                    }
                    await U.ApplyAsync(installDir, plan, P, cts.Token);
                }

                bar.Value = 1000;
                Installer.RegisterUninstall(installDir, m.version);
                TryUseGameIcon();
                lblVersion.Text = "Version " + m.version;
                canPlay = true;
                SetStatus(plan.Download.Count > 0 ? "Update complete. Ready to play!" : "You're up to date. Ready to play!",
                    plan.Download.Count > 0 ? plan.Download.Count + " file(s) updated" : " ");
            }
            catch (Exception ex)
            {
                if (cts.IsCancellationRequested) return;
                canPlay = false;
                bar.Value = 0;
                SetStatus(touchedFiles ? "The update didn't finish." : "Couldn't update.",
                    FriendlyMessage(ex) + (touchedFiles ? "  Press Verify Files to retry; finished files are kept." : ""));
            }
            finally
            {
                busy = false;
                RefreshButtons();
            }
        }

        static string FriendlyMessage(Exception ex)
        {
            if (ex is IOException && !(ex is FileNotFoundException) && ex.Message.IndexOf("being used", StringComparison.OrdinalIgnoreCase) >= 0)
                return "A file is in use. Close the game and any other program using the game folder, then try again.";
            if (ex is UnauthorizedAccessException)
                return "Windows blocked access to a file. Close the game, or check the folder isn't read-only.";
            if (ex is HttpRequestException || ex is TaskCanceledException || ex is TimeoutException)
                return "Network problem talking to GitHub. " + ex.Message;
            return ex.Message;
        }

        void ShowNotes()
        {
            if (manifest == null) return;
            string notes = string.IsNullOrWhiteSpace(manifest.notes) ? "No release notes for this version." : manifest.notes;
            txtNotes.Text = ("Version " + manifest.version + (string.IsNullOrEmpty(manifest.released) ? "" : "  ·  " + manifest.released)
                + "\r\n\r\n" + notes).Replace("\r\n", "\n").Replace("\n", "\r\n");
        }

        void TryUseGameIcon()
        {
            try
            {
                string exe = Path.Combine(installDir, Cfg.GameExe);
                if (File.Exists(exe)) Icon = Icon.ExtractAssociatedIcon(exe);
            }
            catch { }
        }

        void Play()
        {
            string exe = Path.Combine(installDir, Cfg.GameExe);
            if (!File.Exists(exe))
            {
                MessageBox.Show(this, "The game executable is missing. Press Verify Files to repair the install.", Cfg.AppName, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            try
            {
                // Players pick Offline / Connect inside the game itself.
                Process.Start(new ProcessStartInfo
                {
                    FileName = exe,
                    WorkingDirectory = installDir,
                    Arguments = S.extraArgs ?? "",
                    UseShellExecute = false
                });
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "Couldn't start the game:\r\n" + ex.Message, Cfg.AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }
            if (S.closeOnPlay) Close();
            else SetStatus("Game started.");
        }

        void BrowseForFolder()
        {
            using (var d = new FolderBrowserDialog { Description = "Choose where to install " + Cfg.AppName, ShowNewFolderButton = true })
            {
                if (d.ShowDialog(this) != DialogResult.OK) return;
                string chosen = d.SelectedPath;
                // An existing game folder is adopted as is; anything else gets its own subfolder.
                bool isGame = File.Exists(Path.Combine(chosen, Cfg.GameExe));
                bool empty = !Directory.EnumerateFileSystemEntries(chosen).Any();
                txtDir.Text = (isGame || empty) ? chosen : Path.Combine(chosen, "TremorRPG");
            }
        }

        void OpenSettings()
        {
            using (var f = new SettingsForm(S, installDir))
            {
                if (f.ShowDialog(this) != DialogResult.OK) return;
                f.Apply(S);
                S.Save();
                if (f.UninstallRequested) BeginInvoke((Action)(async () => await GuardAsync(UninstallAsync)));
            }
        }

        async Task UninstallAsync()
        {
            if (busy) return;
            if (Updater.GameRunning(installDir))
            {
                MessageBox.Show(this, "Close the game first.", Cfg.AppName, MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            var r = MessageBox.Show(this,
                "Remove Tremor RPG from this PC?\r\n\r\nGame files and shortcuts will be deleted.\r\nYour characters and settings (data\\chr, user.cfg) are kept in:\r\n" + installDir,
                "Uninstall " + Cfg.AppName, MessageBoxButtons.YesNo, MessageBoxIcon.Question);
            if (r != DialogResult.Yes)
            {
                if (args.Contains("--uninstall")) Close();
                return;
            }

            busy = true;
            RefreshButtons();
            SetStatus("Uninstalling…");
            string dir = installDir;
            await Task.Run(() => Installer.Uninstall(dir));
            MessageBox.Show(this, "Tremor RPG was removed.\r\nYour characters and settings were left in:\r\n" + dir, Cfg.AppName, MessageBoxButtons.OK, MessageBoxIcon.Information);
            Close();
        }
    }
}
