using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;

namespace TremorLauncher
{
    /// <summary>
    /// The layout, in units of a 1040 x 620 window (MainForm scales it to the screen), and the pictures.
    /// The pictures come from launcher/tools/make_art.py: change a rectangle here and there together.
    /// </summary>
    internal static class Ui
    {
        public const float W = 1040, H = 620;
        public static readonly RectangleF Panel = RectangleF.FromLTRB(24, 140, 600, 500);     // the gold frame
        public const float PanelShadow = 20;                                                  // extra edge in panel.png
        public static readonly RectangleF Body = RectangleF.FromLTRB(84, 204, 536, 452);      // what fits inside it
        public static readonly RectangleF Bar = RectangleF.FromLTRB(40, 550, 742, 568);
        public static readonly RectangleF Main = RectangleF.FromLTRB(776, 508, 1016, 598);    // the big button
        public const float MainGlow = 24;                                                     // extra edge in play_*.png
        public static readonly PointF Logo = new PointF(18, -13);                             // logo.png has a 26 unit edge

        public static readonly Color Gold = Color.FromArgb(236, 196, 104);
        public static readonly Color GoldDim = Color.FromArgb(150, 116, 58);
        public static readonly Color Text = Color.FromArgb(232, 230, 222);
        public static readonly Color Dim = Color.FromArgb(166, 172, 184);
        public static readonly Color Ice = Color.FromArgb(108, 206, 255);
        public static readonly Color Field = Color.FromArgb(14, 19, 29);

        public static Stream Res(string name) { return Assembly.GetExecutingAssembly().GetManifestResourceStream("art/" + name); }

        /// <summary>A picture drawn at 2x, resized to the window's scale.</summary>
        public static Bitmap Load(string name, float scale, bool opaque = false)
        {
            using (Stream st = Res(name))
            using (var src = new Bitmap(st))
            {
                int w = Math.Max(1, (int)Math.Round(src.Width * scale / 2)), h = Math.Max(1, (int)Math.Round(src.Height * scale / 2));
                return Resize(src, w, h, opaque);
            }
        }

        public static Bitmap Resize(Bitmap src, int w, int h, bool opaque)
        {
            var b = new Bitmap(w, h, opaque ? PixelFormat.Format32bppRgb : PixelFormat.Format32bppPArgb);
            using (Graphics g = Graphics.FromImage(b))
            using (var a = new ImageAttributes())
            {
                a.SetWrapMode(WrapMode.TileFlipXY);                     // no light seam at the edges
                g.CompositingMode = CompositingMode.SourceCopy;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(src, new Rectangle(0, 0, w, h), 0, 0, src.Width, src.Height, GraphicsUnit.Pixel, a);
            }
            return b;
        }

        public static void DrawAlpha(Graphics g, Image b, RectangleF r, float alpha)
        {
            if (alpha <= 0.01f) return;
            using (var a = new ImageAttributes())
            {
                a.SetColorMatrix(new ColorMatrix { Matrix33 = Math.Min(1f, alpha) });
                g.DrawImage(b, Rectangle.Round(r), 0, 0, b.Width, b.Height, GraphicsUnit.Pixel, a);
            }
        }

        // ----- the game's font (Junicode Bold, SIL Open Font License) -----

        static PrivateFontCollection fonts;
        static IntPtr fontMem;                                          // GDI+ reads from this for as long as the font is used
        static FontFamily family;
        static FontStyle style = FontStyle.Regular;

        static void LoadFont()
        {
            try
            {
                using (Stream st = Res("trpg.ttf"))
                {
                    var d = new byte[st.Length];
                    int n = 0, k;
                    while (n < d.Length && (k = st.Read(d, n, d.Length - n)) > 0) n += k;
                    fontMem = Marshal.AllocCoTaskMem(d.Length);
                    Marshal.Copy(d, 0, fontMem, d.Length);
                    fonts = new PrivateFontCollection();
                    fonts.AddMemoryFont(fontMem, d.Length);
                }
                family = fonts.Families[0];
                foreach (FontStyle s in new[] { FontStyle.Regular, FontStyle.Bold })
                    if (family.IsStyleAvailable(s)) { style = s; return; }
            }
            catch { }
            family = FontFamily.GenericSerif;
            style = FontStyle.Bold;
        }

        /// <summary>size in layout units: only for drawing with the window's scale transform on.</summary>
        public static Font MakeFont(float size)
        {
            if (family == null) LoadFont();
            return new Font(family, size, style, GraphicsUnit.Pixel);
        }

        public static GraphicsPath TextPath(string text, float size, RectangleF box)
        {
            if (family == null) LoadFont();
            var p = new GraphicsPath();
            p.AddString(text, family, (int)style, size, new PointF(0, 0), StringFormat.GenericTypographic);
            RectangleF b = p.GetBounds();
            using (var m = new Matrix())
            {
                float k = Math.Min(1, box.Width / Math.Max(1, b.Width));
                m.Translate(box.X + box.Width / 2, box.Y + box.Height / 2);
                m.Scale(k, k);
                m.Translate(-(b.X + b.Width / 2), -(b.Y + b.Height / 2));
                p.Transform(m);
            }
            return p;
        }

        public static GraphicsPath Round(RectangleF r, float d)
        {
            var p = new GraphicsPath();
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }
    }

    /// <summary>Embers (and snow around Christmas) drifting over the backdrop.</summary>
    internal sealed class Particles
    {
        sealed class P { public float X, Y, Vx, Vy, Size, Life, Age, Phase; public bool Snow; }
        readonly List<P> list = new List<P>();
        readonly Random r = new Random();
        readonly bool winter;

        public Particles()
        {
            DateTime d = DateTime.Now;
            winter = (d.Month == 12 && d.Day >= 15) || (d.Month == 1 && d.Day <= 5);
            for (int i = 0; i < 44; i++) list.Add(Spawn(new P(), false, true));
            if (winter) for (int i = 0; i < 70; i++) list.Add(Spawn(new P { Snow = true }, true, true));
        }

        float R(float a, float b) { return a + (float)r.NextDouble() * (b - a); }

        P Spawn(P p, bool snow, bool first)
        {
            p.Age = 0;
            p.Phase = R(0, 6.28f);
            if (snow)
            {
                p.X = R(-60, Ui.W); p.Y = first ? R(-10, Ui.H) : -10;
                p.Size = R(2.5f, 8); p.Vy = 14 + p.Size * 5; p.Vx = R(4, 16); p.Life = 100;
            }
            else
            {
                // most of them rise around the knight, the rest from the glow along the bottom
                bool k = r.NextDouble() < .55;
                p.X = k ? R(640, 1040) : R(0, Ui.W); p.Y = k ? R(330, 510) : R(600, 640);
                p.Size = R(4, 13); p.Vy = -R(16, 52); p.Vx = R(-8, 14); p.Life = R(3.5f, 9);
                if (first) p.Age = R(0, p.Life);
                if (first) p.Y += p.Vy * p.Age;
            }
            return p;
        }

        public void Step(float dt)
        {
            foreach (P p in list)
            {
                p.Age += dt;
                p.X += (p.Vx + (float)Math.Sin(p.Phase + p.Age * 1.7) * (p.Snow ? 9 : 14)) * dt;
                p.Y += p.Vy * dt;
                if (p.Snow ? p.Y > Ui.H + 10 : p.Age > p.Life || p.Y < -20) Spawn(p, p.Snow, false);
            }
        }

        public void Draw(Graphics g, Bitmap[] ember, Bitmap[] snow, float s)
        {
            foreach (P p in list)
            {
                float a = p.Snow ? .35f + p.Size * .06f : Math.Min(1, Math.Min(p.Age * 2, (p.Life - p.Age) * .7f)) * (.72f + .28f * (float)Math.Sin(p.Phase * 3 + p.Age * 9));
                Bitmap[] set = p.Snow ? snow : ember;
                int i = (int)(a * set.Length);
                if (i <= 0) continue;
                float d = p.Size * s;
                g.DrawImage(set[Math.Min(i, set.Length - 1)], p.X * s - d / 2, p.Y * s - d / 2, d, d);
            }
        }

        /// <summary>The same sprite at a few strengths, so drawing doesn't need slow per-pixel alpha options.</summary>
        public static Bitmap[] Levels(string name, float scale)
        {
            var o = new Bitmap[8];
            using (Bitmap b = Ui.Load(name, scale))
                for (int i = 0; i < o.Length; i++)
                {
                    o[i] = new Bitmap(b.Width, b.Height, PixelFormat.Format32bppPArgb);
                    using (Graphics g = Graphics.FromImage(o[i])) Ui.DrawAlpha(g, b, new RectangleF(0, 0, b.Width, b.Height), i / 7f);
                }
            return o;
        }
    }
}
