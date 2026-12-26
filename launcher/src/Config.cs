using System;
using System.IO;
using System.Reflection;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace TremorLauncher
{
    internal static class Cfg
    {
        // ===== EDIT THESE TWO: the GitHub repository that hosts the releases =====
        public const string Owner = "RennyC4";
        public const string Repo = "TremorRPG";
        // =========================================================================

        public const string AppName = "Tremor RPG";
        public const string GameExe = "tremorrpg.exe";          // the FTE build shipped in the game files
        public const string LauncherExe = "TremorRPGLauncher.exe";
        public const string StateDir = ".launcher";             // per-install bookkeeping folder

        public static string ReleaseBase { get { return "https://github.com/" + Owner + "/" + Repo + "/releases"; } }
        public static string ManifestUrl { get { return ReleaseBase + "/latest/download/manifest.json"; } }
        public static string LauncherInfoUrl { get { return ReleaseBase + "/download/launcher/launcher.json"; } }

        public static Version LauncherVersion
        {
            get
            {
                Version v = Assembly.GetExecutingAssembly().GetName().Version;
                return new Version(v.Major, v.Minor, Math.Max(v.Build, 0));
            }
        }
    }

    internal static class Json
    {
        static JavaScriptSerializer Make() { return new JavaScriptSerializer { MaxJsonLength = int.MaxValue }; }
        public static T Parse<T>(string s) { return Make().Deserialize<T>(s); }
        public static string Write(object o) { return Make().Serialize(o); }
    }

    /// <summary>Per-user launcher settings (%LocalAppData%\TremorRPGLauncher\settings.json).</summary>
    internal sealed class Settings
    {
        public string installDir = "";
        public bool closeOnPlay = true;
        public string extraArgs = "";
        public bool music = true;       // music and button sounds
        public int volume = 55;         // of the music, 0..100
        public bool effects = true;     // embers, fog, snow, glow

        public static string FilePath
        {
            get
            {
                return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "TremorRPGLauncher", "settings.json");
            }
        }

        public static Settings Load()
        {
            try
            {
                if (File.Exists(FilePath))
                {
                    Settings s = Json.Parse<Settings>(File.ReadAllText(FilePath));
                    if (s != null) return s;
                }
            }
            catch { }
            return new Settings();
        }

        public void Save()
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(FilePath));
                File.WriteAllText(FilePath, Json.Write(this));
            }
            catch { }
        }

        /// <summary>The game folder: the folder the launcher sits in if it holds the game, else the saved one.</summary>
        public static string ResolveInstallDir(Settings s)
        {
            string exeDir = Path.GetDirectoryName(Application.ExecutablePath);
            if (File.Exists(Path.Combine(exeDir, Cfg.GameExe))) return exeDir;
            if (!string.IsNullOrEmpty(s.installDir) && Directory.Exists(s.installDir)) return s.installDir;
            return null;
        }
    }
}
