using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using WinTimer = System.Windows.Forms.Timer;

namespace TremorLauncher
{
    /// <summary>
    /// The launcher window. Borderless and fully painted by hand: the pictures and the layout are in Ui.cs, everything is in
    /// 1040 x 620 layout units, and "scale" turns those into pixels. Clickable things are "Hot" rectangles (mouse and keyboard).
    /// </summary>
    internal sealed class MainForm : Form
    {
        readonly Settings S = Settings.Load();
        readonly Updater U = new Updater();
        readonly Progress P = new Progress();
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

        // what's shown
        enum Page { News, Settings, Install }
        Page page = Page.News;
        string status = "Starting…", detail = " ", version = "";
        float progress, barShown;
        bool gameStarted;
        Process game;
        double closeAt;

        // animation
        readonly WinTimer frame = new WinTimer { Interval = 33 };
        readonly Stopwatch clock = Stopwatch.StartNew();
        double lastFrame, lastText, slowPaint;
        readonly Particles particles = new Particles();
        readonly Music music = new Music();

        // pictures at the current scale
        float scale = 1, dpi = 1;
        Bitmap backdrop, panel, logo, logoGlow, fog, barTex;
        readonly Dictionary<string, Bitmap> mainPics = new Dictionary<string, Bitmap>();
        Bitmap[] ember, snow;

        readonly TextBox txtDir = new TextBox(), txtArgs = new TextBox();
        bool desktopShortcut = true;

        static readonly string[] Tips =
        {
            "Rest at a bonfire and you'll come back there when you fall.",
            "Press F next to someone to talk or trade.",
            "Hold the right mouse button to raise your shield.",
            "Hold Left Shift to sprint. X sneaks.",
            "The middle mouse button locks on to a target.",
            "Keys 1 to 0 use whatever you put on your hotbar.",
            "Press Enter to chat, or / to type a command.",
            "R switches between first and third person.",
            "O opens your friends, guild and emotes.",
            "Slow computer? In the game's Settings, lower Render Scale and Draw Distance."
        };
        int tipShown;
        readonly int tipStart = new Random().Next(1000);

        public MainForm(string[] a)
        {
            args = a ?? new string[0];
            BuildUi();
            Shown += async (s, e) => await GuardAsync(StartupAsync);
            FormClosing += (s, e) => { cts.Cancel(); frame.Stop(); SaveTexts(); music.Close(); };
            frame.Tick += (s, e) => OnFrame();
            frame.Start();
        }

        // ===================== window =====================

        const int WM_DPICHANGED = 0x02E0, WM_NCLBUTTONDOWN = 0xA1, HTCAPTION = 2;
        [DllImport("user32.dll")] static extern bool ReleaseCapture();
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, IntPtr l);

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams p = base.CreateParams;
                p.Style |= 0x20000 | 0x80000;       // minimise box + system menu: the taskbar button works as usual
                p.ClassStyle |= 0x20000;            // drop shadow
                return p;
            }
        }

        void BuildUi()
        {
            Text = Cfg.AppName + " Launcher";
            AutoScaleMode = AutoScaleMode.None;     // scaled by hand, see ApplyScale
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            BackColor = Color.FromArgb(10, 10, 14);
            KeyPreview = true;
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Opaque, true);
            try { using (Stream st = Ui.Res("launcher.ico")) Icon = new Icon(st); } catch { }

            foreach (TextBox t in new[] { txtDir, txtArgs })
            {
                t.BorderStyle = BorderStyle.None;
                t.BackColor = Ui.Field;
                t.ForeColor = Ui.Text;
                t.Visible = false;
                Controls.Add(t);
            }
            txtDir.Text = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TremorRPG");
            txtDir.AccessibleName = "Install folder";
            txtArgs.Text = S.extraArgs ?? "";
            txtArgs.AccessibleName = "Game arguments";

            using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) dpi = g.DpiX / 96f;
            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            ApplyScale(wa);
            Location = new Point(wa.X + (wa.Width - Width) / 2, wa.Y + (wa.Height - Height) / 2);

            BuildHots();
            SetNews("Loading the news…");
        }

        /// <summary>Follows Windows' scaling, a bit larger on big screens, and never larger than the screen.</summary>
        void ApplyScale(Rectangle wa)
        {
            float big = Math.Max(1, Math.Min(1.35f, Math.Min(wa.Width / dpi / 1660f, wa.Height / dpi / 900f)));
            float s = Math.Min(dpi * big, Math.Min(wa.Width * .97f / Ui.W, wa.Height * .97f / Ui.H));
            scale = Math.Max(.5f, s);
            ClientSize = new Size((int)Math.Round(Ui.W * scale), (int)Math.Round(Ui.H * scale));

            foreach (Bitmap b in new[] { backdrop, panel, logo, logoGlow, fog, barTex }.Concat(mainPics.Values).Concat(ember ?? new Bitmap[0]).Concat(snow ?? new Bitmap[0]))
                if (b != null) b.Dispose();
            backdrop = Exact(Ui.Load("backdrop.jpg", scale, true));
            panel = Ui.Load("panel.png", scale);
            logo = Ui.Load("logo.png", scale);
            logoGlow = Ui.Load("logo_glow.png", scale);
            fog = Ui.Load("fog.png", scale * 2);
            for (int y = 0; y < fog.Height; y++)                // it repeats sideways: no fading at the outer columns
                for (int i = 0; i < 2; i++) { fog.SetPixel(i, y, fog.GetPixel(2, y)); fog.SetPixel(fog.Width - 1 - i, y, fog.GetPixel(fog.Width - 3, y)); }
            barTex = Ui.Load("bar.png", scale, true);
            foreach (string n in new[] { "normal", "hover", "down", "off" }) mainPics[n] = Ui.Load("play_" + n + ".png", scale);
            ember = Particles.Levels("ember.png", scale);
            snow = Particles.Levels("snow.png", scale);
            PlaceTextBoxes();
            newsHeight = -1;
            Invalidate();
        }

        Bitmap Exact(Bitmap b)
        {
            if (b.Size == ClientSize) return b;
            using (b) return Ui.Resize(b, ClientSize.Width, ClientSize.Height, true);
        }

        [DllImport("user32.dll")] static extern int GetDpiForWindow(IntPtr h);

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            int v = 0;
            try { v = GetDpiForWindow(Handle); } catch { }      // Windows 10 1607 and later
            if (v <= 0 || Math.Abs(v / 96f - dpi) < .01f) return;
            dpi = v / 96f;                                      // the scaling was changed since signing in
            Rectangle wa = Screen.FromHandle(Handle).WorkingArea;
            ApplyScale(wa);
            Location = new Point(wa.X + (wa.Width - Width) / 2, wa.Y + (wa.Height - Height) / 2);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_DPICHANGED)             // dragged to a screen with another scaling
            {
                int v = (int)(m.WParam.ToInt64() & 0xffff);
                if (v > 0) dpi = v / 96f;
                Point p = Location;
                ApplyScale(Screen.FromPoint(new Point(p.X + Width / 2, p.Y + Height / 2)).WorkingArea);
                Location = p;
                m.Result = IntPtr.Zero;
                return;
            }
            base.WndProc(ref m);
        }

        // ===================== things to click =====================

        enum Kind { Nav, Icon, Main, Button, Check, Slider, Text }
        sealed class Hot
        {
            public string Id, Text, Tip;
            public Kind Kind;
            public RectangleF R;
            public Func<bool> On = () => true;      // can be clicked
            public Func<bool> Show = () => true;    // is there at all
            public Func<bool> Lit = () => false;    // checked / the current page
            public Action Do;
            public TextBox Box;
            public float Glow;                      // 0..1, eases in under the mouse
        }
        readonly List<Hot> hots = new List<Hot>();
        Hot over, held, focus;
        bool showFocus;                             // only once the keyboard is used
        bool dragNews;
        readonly ToolTip tip = new ToolTip { InitialDelay = 500 };

        Hot Add(Kind k, string id, string text, float x, float y, float w, float h, Action act)
        {
            var o = new Hot { Kind = k, Id = id, Text = text, R = new RectangleF(x, y, w, h), Do = act };
            hots.Add(o);
            return o;
        }

        void BuildHots()
        {
            Func<bool> installed = () => installDir != null;
            Hot h;

            h = Add(Kind.Nav, "news", "NEWS", 322, 22, 86, 38, () => ShowPage(installDir == null ? Page.Install : Page.News));
            h.Lit = () => page != Page.Settings;
            h = Add(Kind.Nav, "settings", "SETTINGS", 416, 22, 122, 38, () => ShowPage(Page.Settings));
            h.Lit = () => page == Page.Settings;
            h = Add(Kind.Nav, "verify", "VERIFY FILES", 546, 22, 152, 38, async () => { ShowPage(Page.News); await GuardAsync(() => UpdateAsync(true)); });
            h.Show = installed;
            h.On = () => !busy;
            h.Tip = "Checks every game file and downloads the ones that are missing or damaged";

            h = Add(Kind.Icon, "sound", "", 912, 20, 34, 34, () => { S.music = !S.music; S.Save(); });
            h.Tip = "Music and sounds on / off";
            Add(Kind.Icon, "min", "", 950, 20, 34, 34, () => WindowState = FormWindowState.Minimized).Tip = "Minimise";
            Add(Kind.Icon, "close", "", 988, 20, 34, 34, Close).Tip = "Close";

            h = Add(Kind.Main, "main", "", Ui.Main.X, Ui.Main.Y, Ui.Main.Width, Ui.Main.Height, MainButton);
            h.On = () => MainText() != null && !busy && !gameStarted;

            // first run
            float x = Ui.Body.X, y = Ui.Body.Y, w = Ui.Body.Width;
            Func<bool> ins = () => page == Page.Install;
            h = Add(Kind.Text, "dir", "", x, y + 112, w - 104, 30, null);
            h.Box = txtDir; h.Show = ins;
            h = Add(Kind.Button, "browse", "Browse…", x + w - 96, y + 112, 96, 30, BrowseForFolder);
            h.Show = ins; h.On = () => !busy;
            h = Add(Kind.Check, "desktop", "Create a desktop shortcut", x, y + 158, 240, 24, () => desktopShortcut = !desktopShortcut);
            h.Show = ins; h.Lit = () => desktopShortcut;

            // settings
            Func<bool> set = () => page == Page.Settings;
            Add2(Add(Kind.Check, "music", "Music and sounds", x, y + 34, 190, 24, () => { S.music = !S.music; S.Save(); }), set, () => S.music);
            h = Add(Kind.Slider, "volume", "", x + 214, y + 34, w - 214, 24, null);
            h.Show = set; h.On = () => S.music;
            Add2(Add(Kind.Check, "effects", "Embers, fog and snow", x, y + 66, 260, 24, () => { S.effects = !S.effects; S.Save(); Invalidate(); }), set, () => S.effects);
            Add2(Add(Kind.Check, "closeplay", "Close the launcher when the game starts", x, y + 98, 360, 24, () => { S.closeOnPlay = !S.closeOnPlay; S.Save(); }), set, () => S.closeOnPlay);
            h = Add(Kind.Text, "args", "", x + 132, y + 134, w - 132, 28, null);
            h.Box = txtArgs; h.Show = set;
            h = Add(Kind.Button, "folder", "Open game folder", x, y + 180, 164, 32, () => { try { Process.Start("explorer.exe", "\"" + installDir + "\""); } catch { } });
            h.Show = () => set() && installed();
            h = Add(Kind.Button, "uninstall", "Uninstall…", x + w - 120, y + 180, 120, 32, async () => await GuardAsync(UninstallAsync));
            h.Show = () => set() && installed(); h.On = () => !busy;
        }

        static void Add2(Hot h, Func<bool> show, Func<bool> lit) { h.Show = show; h.Lit = lit; }

        /// <summary>What the big button does right now, null = nothing.</summary>
        string MainText()
        {
            if (busy) return null;
            if (installDir == null) return "INSTALL";
            return canPlay ? "PLAY" : "RETRY";
        }

        async void MainButton()
        {
            string t = MainText();
            if (t == "INSTALL") await GuardAsync(InstallAsync);
            else if (t == "RETRY") await GuardAsync(() => UpdateAsync(true));
            else if (t == "PLAY") Play();
        }

        void ShowPage(Page p)
        {
            SaveTexts();
            page = p;
            focus = null;
            PlaceTextBoxes();
            Invalidate();
        }

        void SaveTexts()
        {
            string a = txtArgs.Text.Trim();
            if (a == (S.extraArgs ?? "")) return;
            S.extraArgs = a;
            S.Save();
        }

        void PlaceTextBoxes()
        {
            foreach (Hot h in hots)
            {
                if (h.Box == null) continue;
                bool v = h.Show();
                if (v)
                {
                    Font old = h.Box.Font;
                    h.Box.Font = new Font("Segoe UI", 13.5f * scale, GraphicsUnit.Pixel);
                    if (h.Box.Tag != null) old.Dispose();
                    h.Box.Tag = this;
                    int hh = h.Box.Height;
                    h.Box.SetBounds((int)((h.R.X + 8) * scale), (int)((h.R.Y + h.R.Height / 2) * scale) - hh / 2, (int)((h.R.Width - 16) * scale), hh);
                }
                h.Box.Visible = v;
                h.Box.Enabled = !busy;
            }
        }

        void RefreshButtons()
        {
            PlaceTextBoxes();
            Invalidate();
        }

        void SetStatus(string text, string more = " ")
        {
            status = text;
            detail = more;
            Invalidate();
        }

        // ----- mouse -----

        PointF Unit(Point p) { return new PointF(p.X / scale, p.Y / scale); }

        Hot At(PointF p)
        {
            for (int i = hots.Count - 1; i >= 0; i--)
                if (hots[i].Show() && hots[i].R.Contains(p)) return hots[i];
            return null;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            PointF u = Unit(e.Location);
            if (held != null && held.Kind == Kind.Slider) { SetVolume(u.X); return; }
            if (dragNews) { ScrollTo(u.Y); return; }
            Hot h = At(u);
            if (h != null && !h.On()) h = null;
            if (h == over) return;
            over = h;
            Cursor = h != null && h.Box == null ? Cursors.Hand : Cursors.Default;
            tip.SetToolTip(this, h == null ? null : h.Tip);
            Invalidate();
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            over = null;
            Invalidate();
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left) return;
            showFocus = false;
            PointF u = Unit(e.Location);
            Hot h = At(u);
            if (h != null)
            {
                if (!h.On()) return;
                held = h;
                if (h.Box != null) h.Box.Focus();
                else ActiveControl = null;
                if (h.Kind == Kind.Slider) SetVolume(u.X);
                Invalidate();
            }
            else if (page == Page.News && NewsBar().Contains(u)) { dragNews = true; ScrollTo(u.Y); }
            else if (!Ui.Body.Contains(u))
            {
                ActiveControl = null;
                try { ReleaseCapture(); SendMessage(Handle, WM_NCLBUTTONDOWN, (IntPtr)HTCAPTION, IntPtr.Zero); }     // move the window
                catch { }
            }
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            Hot h = held;
            held = null;
            if (dragNews) { dragNews = false; return; }
            if (h == null) return;
            if (h.Kind == Kind.Slider) S.Save();
            else if (h.R.Contains(Unit(e.Location))) Press(h);
            Invalidate();
        }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            ScrollBy(-e.Delta / 120f * 48);
        }

        void Press(Hot h)
        {
            if (h.Do == null || !h.On()) return;
            if (S.music && h.Id != "close") music.Click(h.Kind == Kind.Main && MainText() == "PLAY");
            h.Do();
            Invalidate();
        }

        void SetVolume(float x)
        {
            Hot h = hots.First(q => q.Id == "volume");
            S.volume = (int)Math.Round(100 * Math.Max(0, Math.Min(1, (x - h.R.X - 8) / (h.R.Width - 58))));
            Invalidate();
        }

        // ----- keyboard -----

        protected override bool ProcessCmdKey(ref Message msg, Keys k)
        {
            bool typing = ActiveControl is TextBox;
            if (k == Keys.Tab || k == (Keys.Tab | Keys.Shift))
            {
                List<Hot> l = hots.Where(h => h.Show() && h.On()).ToList();
                int i = typing ? l.FindIndex(h => h.Box == ActiveControl) : l.IndexOf(focus);
                i = i < 0 ? (k == Keys.Tab ? l.FindIndex(h => h.Id == "main") : l.Count - 1) : (i + (k == Keys.Tab ? 1 : l.Count - 1)) % l.Count;
                focus = l[Math.Max(0, i)];
                showFocus = true;
                if (focus.Box != null) { focus.Box.Focus(); focus.Box.SelectAll(); }
                else ActiveControl = null;
                Invalidate();
                return true;
            }
            if (k == Keys.Escape && page == Page.Settings) { ShowPage(installDir == null ? Page.Install : Page.News); return true; }
            if (typing && k == Keys.Enter && page == Page.Install) { Press(hots.First(h => h.Id == "main")); return true; }
            if (!typing)
            {
                bool f = showFocus && focus != null && focus.Show() && focus.On();
                if (k == Keys.Enter || k == Keys.Space)
                {
                    Press(f ? focus : hots.First(h => h.Id == "main"));
                    return true;
                }
                if (f && focus.Kind == Kind.Slider && (k == Keys.Left || k == Keys.Right))
                {
                    S.volume = Math.Max(0, Math.Min(100, S.volume + (k == Keys.Right ? 5 : -5)));
                    S.Save();
                    Invalidate();
                    return true;
                }
                float by = k == Keys.Down ? 32 : k == Keys.Up ? -32 : k == Keys.PageDown ? 200 : k == Keys.PageUp ? -200 : k == Keys.Home ? -99999 : k == Keys.End ? 99999 : 0;
                if (by != 0) { ScrollBy(by); return true; }
            }
            return base.ProcessCmdKey(ref msg, k);
        }

        // ===================== news =====================

        // "# text" is a heading, "- text" a bullet, everything else a paragraph
        sealed class Line { public string Text; public char Kind; public float Y, H; }
        readonly List<Line> news = new List<Line>();
        float newsHeight = -1, newsY;

        void SetNews(string t)
        {
            news.Clear();
            foreach (string raw in t.Replace("\r", "").Split('\n'))
            {
                string l = raw.Trim();
                char k = 'p';
                if (l.StartsWith("#")) { k = 'h'; l = l.TrimStart('#').Trim(); }
                else if (l.Length > 2 && (l[0] == '-' || l[0] == '*' || l[0] == '•') && l[1] == ' ') { k = 'b'; l = l.Substring(2).Trim(); }
                else if (l.Length == 0) k = ' ';
                news.Add(new Line { Text = l.Replace("**", "").Replace("`", ""), Kind = k });
            }
            newsHeight = -1;
            newsY = 0;
            Invalidate();
        }

        void LayoutNews(Graphics g)
        {
            if (newsHeight >= 0) return;
            float y = 0;
            foreach (Line l in news)
            {
                l.Y = y;
                l.H = l.Kind == ' ' ? 9 : g.MeasureString(l.Text, l.Kind == 'h' ? fHead : fBody, new SizeF(NewsWidth(l), 9999)).Height + (l.Kind == 'h' ? 8 : 3);
                y += l.H;
            }
            newsHeight = y;
            ScrollBy(0);
        }

        static float NewsWidth(Line l) { return Ui.Body.Width - 20 - (l.Kind == 'b' ? 18 : 0); }
        float NewsMax { get { return Math.Max(0, newsHeight - Ui.Body.Height); } }
        RectangleF NewsBar() { return NewsMax <= 0 ? RectangleF.Empty : new RectangleF(Ui.Body.Right - 10, Ui.Body.Y, 12, Ui.Body.Height); }

        void ScrollBy(float d)
        {
            if (page != Page.News) return;
            newsY = Math.Max(0, Math.Min(NewsMax, newsY + d));
            Invalidate();
        }

        void ScrollTo(float y)
        {
            newsY = NewsMax * Math.Max(0, Math.Min(1, (y - Ui.Body.Y - 20) / (Ui.Body.Height - 40)));
            Invalidate();
        }

        // ===================== animation =====================

        bool Animated { get { return S.effects && !gameStarted && slowPaint < 45 && !SystemInformation.TerminalServerSession; } }

        void OnFrame()
        {
            double now = clock.Elapsed.TotalSeconds;
            float dt = (float)Math.Min(.1, now - lastFrame);
            lastFrame = now;

            if (now - lastText > .2) { lastText = now; OnProgress(); WatchGame(); }

            bool hidden = WindowState == FormWindowState.Minimized;
            music.Target = S.music && !gameStarted && !hidden ? S.volume / 100f : 0;
            music.Step(dt);
            if (closeAt > 0 && now >= closeAt) { closeAt = 0; Close(); return; }
            if (hidden) return;

            bool moving = false;
            foreach (Hot h in hots)
            {
                float t = h == over || (showFocus && h == focus) ? 1 : 0;
                if (h.Glow != t) { h.Glow = Math.Abs(t - h.Glow) < .02f ? t : h.Glow + (t - h.Glow) * Math.Min(1, dt * 12); moving = true; }
            }
            if (tipShown != (int)(now / 9)) { tipShown = (int)(now / 9); moving = true; }
            if (barShown != progress) { barShown = progress < barShown || Math.Abs(progress - barShown) < .001f ? progress : barShown + (progress - barShown) * Math.Min(1, dt * 6); moving = true; }

            if (Animated) particles.Step(dt);
            if (Animated || moving || busy)
                using (var r = new Region(ClientRectangle))
                {
                    r.Exclude(Px(RectangleF.Inflate(Ui.Body, 6, 4)));       // the text only redraws when it changes
                    Invalidate(r);
                }
            // a third of the frame rate behind other windows, and on machines that take long to draw it
            frame.Interval = !Animated ? 60 : slowPaint > 20 ? 80 : ActiveForm == null ? 100 : 33;
        }

        Rectangle Px(RectangleF r) { return Rectangle.FromLTRB((int)Math.Floor(r.Left * scale), (int)Math.Floor(r.Top * scale), (int)Math.Ceiling(r.Right * scale), (int)Math.Ceiling(r.Bottom * scale)); }

        // ===================== painting =====================

        readonly Font fHead = Ui.MakeFont(20), fBody = Ui.MakeFont(15.5f), fNav = Ui.MakeFont(17), fStatus = Ui.MakeFont(18), fSmall = Ui.MakeFont(14);
        static readonly StringFormat Mid = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap };
        static readonly StringFormat LeftMid = new StringFormat { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap, Trimming = StringTrimming.EllipsisCharacter };
        static readonly StringFormat Right_ = new StringFormat { Alignment = StringAlignment.Far };

        protected override void OnPaint(PaintEventArgs e)
        {
            long t0 = clock.ElapsedTicks;
            Graphics g = e.Graphics;
            float t = (float)clock.Elapsed.TotalSeconds;

            g.CompositingMode = CompositingMode.SourceCopy;
            g.InterpolationMode = InterpolationMode.NearestNeighbor;
            g.DrawImage(backdrop, new Rectangle(0, 0, backdrop.Width, backdrop.Height));
            g.CompositingMode = CompositingMode.SourceOver;
            g.PixelOffsetMode = PixelOffsetMode.HighSpeed;

            if (Animated)
            {
                int w = fog.Width;
                int x = -(int)(t * 9 * scale % w), x2 = -(int)((t * 15 * scale + w * .4f) % w);
                for (int i = 0; i < 2; i++)
                {
                    g.DrawImage(fog, new Rectangle(x + i * w, (int)(300 * scale), w, fog.Height));
                    g.DrawImage(fog, new Rectangle(x2 + i * w, (int)(395 * scale), w, fog.Height));
                }
                g.InterpolationMode = InterpolationMode.Bilinear;
                particles.Draw(g, ember, snow, scale);
                g.InterpolationMode = InterpolationMode.NearestNeighbor;
            }
            g.DrawImage(panel, new Rectangle((int)Math.Round((Ui.Panel.X - Ui.PanelShadow) * scale), (int)Math.Round((Ui.Panel.Y - Ui.PanelShadow) * scale), panel.Width, panel.Height));

            var lr = new RectangleF(Ui.Logo.X * scale, Ui.Logo.Y * scale, logo.Width, logo.Height);
            g.DrawImage(logo, Rectangle.Round(lr));
            Ui.DrawAlpha(g, logoGlow, lr, Animated ? .45f + .28f * (float)Math.Sin(t * 1.5) + .12f * (float)Math.Sin(t * 4.1) : .5f);

            PaintBar(g, t);
            PaintMain(g, t);

            g.ScaleTransform(scale, scale);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.TextRenderingHint = TextRenderingHint.AntiAlias;
            PaintStatus(g, t);
            foreach (Hot h in hots) if (h.Show()) PaintHot(g, h);
            if (g.IsVisible(Ui.Body)) PaintPage(g);

            // a running average of how long this takes, for OnFrame
            double ms = (clock.ElapsedTicks - t0) * 1000.0 / Stopwatch.Frequency;
            slowPaint = slowPaint <= 0 ? Math.Min(ms, 10) : slowPaint * .95 + ms * .05;
        }

        void Shadowed(Graphics g, string s, Font f, Color c, RectangleF r, StringFormat sf)
        {
            using (var b = new SolidBrush(Color.FromArgb(c.A * 200 / 255, 0, 0, 0))) g.DrawString(s, f, b, new RectangleF(r.X + 1, r.Y + 1.4f, r.Width, r.Height), sf);
            using (var b = new SolidBrush(c)) g.DrawString(s, f, b, r, sf);
        }

        void PaintBar(Graphics g, float t)
        {
            RectangleF b = Ui.Bar;
            float w = b.Width * Math.Max(0, Math.Min(1, barShown));
            if (w < 1) return;
            GraphicsState st = g.Save();
            float m = b.Y + b.Height / 2;
            var shape = new[] { new PointF((b.X - 4) * scale, m * scale), new PointF((b.X + 6) * scale, b.Y * scale), new PointF((b.Right - 6) * scale, b.Y * scale),
                new PointF((b.Right + 4) * scale, m * scale), new PointF((b.Right - 6) * scale, b.Bottom * scale), new PointF((b.X + 6) * scale, b.Bottom * scale) };
            g.IntersectClip(new RectangleF((b.X - 5) * scale, b.Y * scale - 1, (w + 5 + (barShown >= 1 ? 5 : 0)) * scale, b.Height * scale + 2));
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (var br = new TextureBrush(barTex, WrapMode.Tile))
            {
                br.TranslateTransform((int)((b.X - 5) * scale - (Animated || busy ? t * 26 * scale % barTex.Width : 0)), (int)(b.Y * scale));
                g.FillPolygon(br, shape);
            }
            if (busy)
            {   // a gleam running along it
                float gx = (b.X + (t * 260 % (b.Width + 200)) - 100) * scale, gw = 90 * scale;
                g.IntersectClip(new RectangleF(gx, 0, gw, Ui.H * scale));
                using (var br = new LinearGradientBrush(new RectangleF(gx - 1, 0, gw + 2, 10), Color.Transparent, Color.Transparent, 0f))
                {
                    br.InterpolationColors = new ColorBlend { Colors = new[] { Color.FromArgb(0, 255, 240, 190), Color.FromArgb(120, 255, 240, 190), Color.FromArgb(0, 255, 240, 190) }, Positions = new[] { 0f, .5f, 1f } };
                    g.FillPolygon(br, shape);
                }
            }
            g.Restore(st);
            if (barShown < 1 && busy)
            {
                float d = (46 + 8 * (float)Math.Sin(t * 9)) * scale;
                g.InterpolationMode = InterpolationMode.Bilinear;
                g.DrawImage(ember[7], (b.X + w) * scale - d / 2, m * scale - d / 2, d, d);
            }
        }

        readonly Dictionary<string, GraphicsPath> mainTexts = new Dictionary<string, GraphicsPath>();

        void PaintMain(Graphics g, float t)
        {
            Hot h = hots.First(q => q.Id == "main");
            bool on = h.On();
            float e = Ui.MainGlow;
            var r = new RectangleF((h.R.X - e) * scale, (h.R.Y - e) * scale, mainPics["normal"].Width, mainPics["normal"].Height);
            bool down = held == h && over == h;
            g.DrawImage(mainPics[!on ? "off" : down ? "down" : "normal"], Rectangle.Round(r));
            if (on && !down) Ui.DrawAlpha(g, mainPics["hover"], r, Math.Max(h.Glow, Animated && MainText() == "PLAY" ? .28f + .28f * (float)Math.Sin(t * 2.6) : 0));

            string s = gameStarted ? "PLAYING" : MainText() ?? "UPDATING";
            GraphicsPath p;
            if (!mainTexts.TryGetValue(s, out p))
                mainTexts[s] = p = Ui.TextPath(s, s == "PLAY" ? 44 : 34, RectangleF.Inflate(new RectangleF(0, 0, h.R.Width, h.R.Height), -40, -18));
            GraphicsState st = g.Save();
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.ScaleTransform(scale, scale);
            g.TranslateTransform(h.R.X, h.R.Y + (down ? 1.5f : 0));
            using (var pen = new Pen(Color.FromArgb(on ? 230 : 150, 18, 7, 2), 6) { LineJoin = LineJoin.Round }) g.DrawPath(pen, p);
            RectangleF b = p.GetBounds();
            using (var br = new LinearGradientBrush(new RectangleF(b.X, b.Y - 1, b.Width, b.Height + 2), on ? Color.FromArgb(255, 250, 222) : Color.FromArgb(150, 154, 162), on ? Color.FromArgb(246, 178, 66) : Color.FromArgb(96, 100, 110), 90f))
                g.FillPath(br, p);
            g.Restore(st);
        }

        void PaintStatus(Graphics g, float t)
        {
            Shadowed(g, status, fStatus, Ui.Text, new RectangleF(36, 514, 706, 32), LeftMid);
            float vw = version.Length > 0 ? g.MeasureString(version, fSmall).Width + 16 : 0;
            if (version.Length > 0) Shadowed(g, version, fSmall, Ui.Dim, new RectangleF(442, 575, 300, 20), Right_);

            string d = detail;
            Color c = Ui.Dim;
            if (string.IsNullOrWhiteSpace(d) && !busy)
            {   // nothing to report: a tip, a new one every 9 seconds
                double k = t / 9.0;
                d = "Tip: " + Tips[(tipStart + (int)k) % Tips.Length];
                double f = k - Math.Floor(k);
                float a = Animated ? (float)Math.Min(1, Math.Min(f, 1 - f) * 14) : 1;
                c = Color.FromArgb((int)(a * 255), Ui.Gold);
            }
            Shadowed(g, d, fSmall, c, new RectangleF(37, 575, 705 - vw, 40), StringFormat.GenericDefault);
        }

        static Color Mix(Color a, Color b, float t) { return Color.FromArgb((int)(a.A + (b.A - a.A) * t), (int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t)); }

        void PaintHot(Graphics g, Hot h)
        {
            bool on = h.On(), lit = h.Lit();
            float k = on ? h.Glow : 0;
            RectangleF r = h.R;
            float cx = r.X + r.Width / 2, cy = r.Y + r.Height / 2;
            Color ink = !on ? Color.FromArgb(120, Ui.Dim) : Mix(Ui.Text, Ui.Gold, k);

            switch (h.Kind)
            {
                case Kind.Nav:
                {
                    Shadowed(g, h.Text, fNav, !on ? ink : lit ? Ui.Gold : ink, r, Mid);
                    float w = lit ? 1 : k;
                    if (w > 0)
                        using (var b = new LinearGradientBrush(new RectangleF(r.X - 1, 0, r.Width + 2, 1), Color.Transparent, Color.Transparent, 0f))
                        {
                            Color c = Color.FromArgb((int)(230 * w), lit ? Ui.Gold : Ui.GoldDim), z = Color.FromArgb(0, c);
                            b.InterpolationColors = new ColorBlend { Colors = new[] { z, c, z }, Positions = new[] { 0f, .5f, 1f } };
                            g.FillRectangle(b, r.X, r.Bottom - 5, r.Width, 2);
                        }
                    break;
                }
                case Kind.Icon:
                {
                    using (GraphicsPath p = Ui.Round(r, 10))
                    using (var b = new SolidBrush(Color.FromArgb((int)(95 + 90 * k), h.Id == "close" && k > 0 ? Mix(Color.Black, Color.FromArgb(170, 30, 16), k) : Color.Black)))
                    using (var e = new Pen(Color.FromArgb((int)(90 + 140 * k), Ui.Gold), 1)) { g.FillPath(b, p); g.DrawPath(e, p); }
                    using (var pen = new Pen(ink, 2) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                    using (var b = new SolidBrush(ink))
                    {
                        if (h.Id == "close") { g.DrawLine(pen, cx - 5.5f, cy - 5.5f, cx + 5.5f, cy + 5.5f); g.DrawLine(pen, cx + 5.5f, cy - 5.5f, cx - 5.5f, cy + 5.5f); }
                        else if (h.Id == "min") g.DrawLine(pen, cx - 6, cy + 4, cx + 6, cy + 4);
                        else
                        {
                            g.FillPolygon(b, new[] { new PointF(cx - 10, cy - 3), new PointF(cx - 6, cy - 3), new PointF(cx - 1, cy - 8), new PointF(cx - 1, cy + 8), new PointF(cx - 6, cy + 3), new PointF(cx - 10, cy + 3) });
                            if (S.music) { g.DrawArc(pen, cx - 3, cy - 4.5f, 8, 9, -60, 120); g.DrawArc(pen, cx - 3, cy - 8, 14, 16, -55, 110); }
                            else { pen.Color = Color.FromArgb(226, 84, 50); g.DrawLine(pen, cx + 3, cy - 4, cx + 10, cy + 4); g.DrawLine(pen, cx + 10, cy - 4, cx + 3, cy + 4); }
                        }
                    }
                    break;
                }
                case Kind.Button:
                {
                    using (GraphicsPath p = Ui.Round(r, 7))
                    using (var b = new LinearGradientBrush(new RectangleF(r.X, r.Y - 1, r.Width, r.Height + 2), Mix(Color.FromArgb(52, 42, 28), Color.FromArgb(104, 74, 34), k), Mix(Color.FromArgb(26, 21, 16), Color.FromArgb(52, 36, 18), k), 90f))
                    using (var e = new Pen(on ? Mix(Ui.GoldDim, Ui.Gold, k) : Color.FromArgb(90, Ui.GoldDim), 1.2f)) { g.FillPath(b, p); g.DrawPath(e, p); }
                    using (var b = new SolidBrush(ink)) g.DrawString(h.Text, fBody, b, r, Mid);
                    break;
                }
                case Kind.Check:
                {
                    var q = new RectangleF(r.X + 1, cy - 8, 16, 16);
                    using (GraphicsPath p = Ui.Round(q, 5))
                    using (var b = new SolidBrush(Ui.Field))
                    using (var e = new Pen(Mix(Ui.GoldDim, Ui.Gold, Math.Max(k, lit ? .7f : 0)), 1.3f)) { g.FillPath(b, p); g.DrawPath(e, p); }
                    if (lit) using (var pen = new Pen(Ui.Gold, 2.4f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
                        g.DrawLines(pen, new[] { new PointF(q.X + 3.5f, cy + .5f), new PointF(q.X + 7, cy + 4), new PointF(q.X + 13, cy - 4.5f) });
                    using (var b = new SolidBrush(ink)) g.DrawString(h.Text, fBody, b, new RectangleF(r.X + 24, r.Y, r.Width, r.Height), LeftMid);
                    break;
                }
                case Kind.Slider:
                {
                    float a = r.X + 8, w = r.Width - 58, x = a + w * S.volume / 100f;
                    using (var b = new SolidBrush(Color.FromArgb(200, 4, 6, 10))) g.FillRectangle(b, a, cy - 3, w, 6);
                    using (var b = new SolidBrush(on ? Color.FromArgb(214, 96, 22) : Color.FromArgb(80, 84, 92))) g.FillRectangle(b, a, cy - 3, x - a, 6);
                    using (var pen = new Pen(Ui.GoldDim, 1)) g.DrawRectangle(pen, a, cy - 3, w, 6);
                    using (var b = new SolidBrush(on ? Mix(Color.FromArgb(214, 172, 84), Color.FromArgb(255, 228, 150), held == h ? 1 : k) : Color.FromArgb(110, 112, 118)))
                        g.FillPolygon(b, new[] { new PointF(x, cy - 9), new PointF(x + 7, cy), new PointF(x, cy + 9), new PointF(x - 7, cy) });
                    using (var b = new SolidBrush(ink)) g.DrawString(S.volume + "%", fSmall, b, new RectangleF(r.Right - 46, r.Y, 50, r.Height), Mid);
                    break;
                }
                case Kind.Text:
                {
                    using (GraphicsPath p = Ui.Round(r, 6))
                    using (var b = new SolidBrush(Ui.Field))
                    using (var e = new Pen(h.Box.Focused ? Ui.Gold : Ui.GoldDim, 1.2f)) { g.FillPath(b, p); g.DrawPath(e, p); }
                    break;
                }
            }
            if (showFocus && h == focus && h.Box == null)
                using (var pen = new Pen(Ui.Ice, 1.4f) { DashStyle = DashStyle.Dot }) g.DrawRectangle(pen, r.X - 3, r.Y - 2, r.Width + 6, r.Height + 4);
        }

        void PaintPage(Graphics g)
        {
            RectangleF b = Ui.Body;
            using (var gold = new SolidBrush(Ui.Gold))
            using (var text = new SolidBrush(Ui.Text))
            using (var dim = new SolidBrush(Ui.Dim))
            {
                if (page == Page.Settings)
                {
                    g.DrawString("Settings", fHead, gold, b.X - 3, b.Y - 4);
                    g.DrawString("Game arguments", fBody, text, new RectangleF(b.X - 2, b.Y + 134, 140, 28), LeftMid);
                    if (installDir != null) g.DrawString(installDir, fSmall, dim, new RectangleF(b.X - 2, b.Y + 218, b.Width, 22), LeftMid);
                    return;
                }
                if (page == Page.Install)
                {
                    g.DrawString("Welcome, traveler!", fHead, gold, b.X - 3, b.Y - 4);
                    g.DrawString("Choose where the game should live, then press Install. No administrator rights needed.", fBody, text, new RectangleF(b.X - 2, b.Y + 30, b.Width, 46));
                    g.DrawString("Install to", fSmall, dim, b.X - 2, b.Y + 89);
                    string v = manifest == null ? "" : "Download size: " + FmtBytes(manifest.files.Sum(f => f.size));
                    g.DrawString(v, fSmall, dim, b.X - 2, b.Y + 198);
                    return;
                }

                LayoutNews(g);
                GraphicsState st = g.Save();
                g.IntersectClip(new RectangleF(b.X - 4, b.Y, b.Width + 4, b.Height));
                foreach (Line l in news)
                {
                    float y = b.Y + l.Y - newsY;
                    if (y > b.Bottom || y + l.H < b.Y || l.Kind == ' ') continue;
                    float x = b.X - 2;
                    if (l.Kind == 'b')
                    {
                        g.FillPolygon(gold, new[] { new PointF(x + 8, y + 6), new PointF(x + 12, y + 10), new PointF(x + 8, y + 14), new PointF(x + 4, y + 10) });
                        x += 18;
                    }
                    g.DrawString(l.Text, l.Kind == 'h' ? fHead : fBody, l.Kind == 'h' ? gold : text, new RectangleF(x, y, NewsWidth(l), l.H + 4));
                }
                g.Restore(st);
                if (NewsMax > 0)
                {
                    RectangleF r = NewsBar();
                    float h = Math.Max(30, r.Height * b.Height / newsHeight), y = r.Y + (r.Height - h) * newsY / NewsMax;
                    using (var br = new SolidBrush(Color.FromArgb(120, 0, 0, 0))) g.FillRectangle(br, r.X + 4, r.Y, 4, r.Height);
                    using (GraphicsPath p = Ui.Round(new RectangleF(r.X + 3, y, 6, h), 5)) g.FillPath(gold, p);
                }
            }
        }

        /// <summary>Turns the updater's counters into text and a bar position.</summary>
        void OnProgress()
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
                progress = Math.Min(1, done / (float)total);
                string eta = "";
                if (speed > 1024)
                {
                    TimeSpan left = TimeSpan.FromSeconds((total - done) / speed);
                    eta = " · " + (left.TotalHours >= 1 ? (int)left.TotalHours + "h " + left.Minutes + "m" : left.Minutes + "m " + left.Seconds + "s") + " left";
                }
                status = "Downloading updates…";
                detail = P.FilesDone + " / " + P.FilesTotal + " files · " + FmtBytes(done) + " of " + FmtBytes(total)
                    + (speed > 0 ? " · " + FmtBytes((long)speed) + "/s" : "") + eta;
            }
            else if (phase == "Checking files" && P.FilesTotal > 0)
            {
                progress = Math.Min(1, P.FilesDone / (float)P.FilesTotal);
                status = "Checking your game files…";
                detail = P.FilesDone + " / " + P.FilesTotal + " · " + P.Current;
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
                ShowPage(Page.Install);
                SetStatus("Welcome! Pick a folder and press Install.");
                RefreshButtons();
                try
                {
                    manifest = await U.FetchManifestAsync(cts.Token);
                    ShowNotes();
                    version = "Latest version: " + manifest.version;
                }
                catch (Exception ex)
                {
                    if (cts.IsCancellationRequested) return;
                    SetNews("# Couldn't load the news\n" + FriendlyMessage(ex));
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
                Installer.Install(dir, desktopShortcut);
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "Couldn't use that folder:\r\n" + ex.Message, Cfg.AppName, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            S.installDir = dir;
            S.Save();
            installDir = dir;
            ShowPage(Page.News);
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
            progress = 0;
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
                    version = canPlay ? "Installed: " + st.version : "";
                    if (manifest == null) SetNews("# Couldn't load the news\n" + FriendlyMessage(ex));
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

                progress = 1;
                Installer.RegisterUninstall(installDir, m.version);
                version = "Version " + m.version;
                canPlay = true;
                SetStatus(plan.Download.Count > 0 ? "Update complete. Ready to play!" : "You're up to date. Ready to play!",
                    plan.Download.Count > 0 ? plan.Download.Count + " file(s) updated" : " ");
            }
            catch (Exception ex)
            {
                if (cts.IsCancellationRequested) return;
                canPlay = false;
                progress = 0;
                SetStatus(touchedFiles ? "The update didn't finish." : "Couldn't update.",
                    FriendlyMessage(ex) + (touchedFiles ? "  Press Retry; finished files are kept." : ""));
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
                return ex.Message.Contains("404") ? "The newest version isn't fully uploaded yet. Please try again in a few minutes."
                    : "Network problem talking to GitHub. " + ex.Message;
            return ex.Message;
        }

        void ShowNotes()
        {
            if (manifest == null) return;
            string notes = string.IsNullOrWhiteSpace(manifest.notes) ? "No release notes for this version." : manifest.notes;
            SetNews("# Version " + manifest.version + (string.IsNullOrEmpty(manifest.released) ? "" : "  ·  " + NiceDate(manifest.released)) + "\n" + notes);
        }

        static string NiceDate(string d)
        {
            DateTime t;
            return DateTime.TryParseExact(d, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out t) ? t.ToString("d MMMM yyyy", CultureInfo.InvariantCulture) : d;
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
                game = Process.Start(new ProcessStartInfo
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
            gameStarted = true;                         // the music fades out (OnFrame); the game has its own
            if (S.closeOnPlay) closeAt = clock.Elapsed.TotalSeconds + 1.0;
            else SetStatus("Game started. Have fun!");
        }

        /// <summary>Back from the game (when the launcher stays open): the Play button and the music return.</summary>
        void WatchGame()
        {
            if (!gameStarted || closeAt > 0 || game == null) return;
            try { if (!game.HasExited) return; } catch { }
            gameStarted = false;
            game.Dispose();
            game = null;
            SetStatus("Welcome back. Ready to play!");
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
            music.Close();                              // lets go of its file
            txtArgs.Text = S.extraArgs;                 // nothing left to save on closing
            SetStatus("Uninstalling…");
            string dir = installDir;
            await Task.Run(() => Installer.Uninstall(dir));
            MessageBox.Show(this, "Tremor RPG was removed.\r\nYour characters and settings were left in:\r\n" + dir, Cfg.AppName, MessageBoxButtons.OK, MessageBoxIcon.Information);
            Close();
        }
    }
}
