using System;
using System.IO;
using System.Media;
using System.Runtime.InteropServices;
using System.Text;

namespace TremorLauncher
{
    /// <summary>
    /// The title theme (looped, with fades) and two button sounds. Uses Windows' own media player (MCI), so nothing has to be
    /// installed; where that's missing (Windows "N" editions without the media pack) the launcher is simply silent.
    /// Call everything from the window's thread: MCI devices belong to the thread that opened them.
    /// </summary>
    internal sealed class Music
    {
        [DllImport("winmm.dll", CharSet = CharSet.Unicode)]
        static extern int mciSendString(string cmd, StringBuilder ret, int len, IntPtr wnd);

        const string Alias = "tremortheme";
        bool open, failed, playing;
        float vol;              // what's set now, 0..1
        int sent = -1;
        SoundPlayer click, play;

        public float Target;    // where the volume is heading, 0..1
        public bool Audible { get { return playing && vol > 0.01f; } }

        public static string TempFile { get { return Path.Combine(Path.GetDirectoryName(Settings.FilePath), "theme.mp3"); } }

        static bool Mci(string cmd)
        {
            try { return mciSendString(cmd, null, 0, IntPtr.Zero) == 0; }
            catch { return false; }     // no winmm
        }

        void Open()
        {
            if (open || failed) return;
            try
            {
                // MCI only plays files
                string f = TempFile;
                Directory.CreateDirectory(Path.GetDirectoryName(f));
                using (Stream s = Ui.Res("theme.mp3"))
                    if (!File.Exists(f) || new FileInfo(f).Length != s.Length)
                        using (FileStream o = File.Create(f)) s.CopyTo(o);
                open = Mci("open \"" + f + "\" type mpegvideo alias " + Alias);
            }
            catch { }
            failed = !open;
        }

        /// <summary>Moves the volume towards Target; starts, pauses and resumes as needed.</summary>
        public void Step(float dt)
        {
            float t = Math.Max(0, Math.Min(1, Target));
            if (t <= 0 && !playing) return;
            Open();
            if (!open) return;
            float v = dt * (t > vol ? .28f : 1.1f);                  // in gently, out quickly
            vol = Math.Abs(t - vol) <= v ? t : vol + Math.Sign(t - vol) * v;
            int n = (int)(vol * vol * 1000);                        // squared: loudness follows the slider
            if (n != sent) { Mci("setaudio " + Alias + " volume to " + n); sent = n; }
            if (!playing && t > 0) playing = Mci("play " + Alias + " repeat");
            else if (playing && t <= 0 && vol <= 0) { Mci("pause " + Alias); playing = false; }
        }

        public void Close()
        {
            if (open) Mci("close " + Alias);
            open = playing = false;
            failed = true;          // for good: the file may be deleted now (uninstall)
        }

        public void Click(bool big)
        {
            try
            {
                if (click == null) { click = new SoundPlayer(Ui.Res("click.wav")); play = new SoundPlayer(Ui.Res("play.wav")); click.Load(); play.Load(); }
                (big ? play : click).Play();
            }
            catch { }
        }
    }
}
