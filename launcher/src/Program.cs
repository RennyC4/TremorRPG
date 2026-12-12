using System;
using System.IO;
using System.Threading;
using System.Windows.Forms;

namespace TremorLauncher
{
    internal static class Program
    {
        static Mutex instance;

        [STAThread]
        static void Main(string[] args)
        {
            bool created;
            instance = new Mutex(true, "Local\\TremorRPGLauncher", out created);
            if (!created) return;                       // already running

            // Clean up the previous exe left behind by a self-update.
            try { File.Delete(Application.ExecutablePath + ".old"); } catch { }
            try { File.Delete(Application.ExecutablePath + ".new"); } catch { }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm(args));
        }

        /// <summary>Lets a freshly started copy of the launcher run (used when restarting after a self-update).</summary>
        public static void ReleaseInstance()
        {
            try { instance.ReleaseMutex(); } catch { }
        }
    }
}
