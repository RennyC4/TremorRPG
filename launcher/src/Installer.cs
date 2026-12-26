using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.Win32;

namespace TremorLauncher
{
    internal static class Installer
    {
        const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\TremorRPG";

        static string StartMenuLink
        {
            get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), Cfg.AppName + ".lnk"); }
        }

        static string DesktopLink
        {
            get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Cfg.AppName + ".lnk"); }
        }

        public static string LauncherPath(string dir) { return Path.Combine(dir, Cfg.LauncherExe); }

        /// <summary>Checks the folder is usable, copies the launcher into it, and creates the shortcuts.</summary>
        public static void Install(string dir, bool desktopShortcut)
        {
            Directory.CreateDirectory(dir);
            string probe = Path.Combine(dir, ".write-test");
            File.WriteAllText(probe, "x");
            File.Delete(probe);

            string target = LauncherPath(dir);
            if (!SamePath(Application.ExecutablePath, target))
                File.Copy(Application.ExecutablePath, target, true);

            CreateShortcut(StartMenuLink, target, dir);
            if (desktopShortcut) CreateShortcut(DesktopLink, target, dir);
        }

        /// <summary>Adds/refreshes the "Apps &amp; features" entry (per-user, no admin needed).</summary>
        public static void RegisterUninstall(string dir, string version)
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.CreateSubKey(UninstallKey))
                {
                    if (k == null) return;
                    string launcher = LauncherPath(dir);
                    k.SetValue("DisplayName", Cfg.AppName);
                    k.SetValue("DisplayVersion", version ?? "");
                    k.SetValue("Publisher", Cfg.AppName);
                    k.SetValue("InstallLocation", dir);
                    k.SetValue("DisplayIcon", Path.Combine(dir, Cfg.GameExe) + ",0");
                    k.SetValue("UninstallString", "\"" + launcher + "\" --uninstall");
                    k.SetValue("NoModify", 1, RegistryValueKind.DWord);
                    k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
                }
            }
            catch { }
        }

        /// <summary>
        /// Removes the files the launcher installed, the shortcuts and the registry entry.
        /// Characters and settings (data\chr, user.cfg, anything the launcher didn't install) are left alone.
        /// </summary>
        public static void Uninstall(string dir)
        {
            State st = Updater.LoadState(dir);
            foreach (string rel in st.files.Keys.ToList())
            {
                try
                {
                    string full = Updater.SafePath(dir, rel);
                    if (File.Exists(full))
                    {
                        File.SetAttributes(full, FileAttributes.Normal);
                        File.Delete(full);
                    }
                }
                catch { }
            }

            try { Directory.Delete(Path.Combine(dir, Cfg.StateDir), true); } catch { }
            try { File.Delete(StartMenuLink); } catch { }
            try { File.Delete(DesktopLink); } catch { }
            try { Registry.CurrentUser.DeleteSubKeyTree(UninstallKey, false); } catch { }
            try { File.Delete(Settings.FilePath); } catch { }
            try { File.Delete(Music.TempFile); Directory.Delete(Path.GetDirectoryName(Music.TempFile)); } catch { }

            PruneEmptyTree(dir);

            // The launcher can't delete itself while running; let a detached cmd do it a moment after we exit.
            try
            {
                string exe = LauncherPath(dir);
                string cmd = "/c timeout /t 3 /nobreak >nul & del /f /q \"" + exe + "\" \"" + exe + ".old\" & rmdir \"" + dir + "\"";
                Process.Start(new ProcessStartInfo("cmd.exe", cmd) { CreateNoWindow = true, UseShellExecute = false, WindowStyle = ProcessWindowStyle.Hidden });
            }
            catch { }
        }

        // ----- helpers -----

        static void PruneEmptyTree(string root)
        {
            try
            {
                foreach (string d in Directory.GetDirectories(root, "*", SearchOption.AllDirectories).OrderByDescending(x => x.Length))
                    if (!Directory.EnumerateFileSystemEntries(d).Any()) Directory.Delete(d);
            }
            catch { }
        }

        static bool SamePath(string a, string b)
        {
            return string.Equals(Path.GetFullPath(a), Path.GetFullPath(b), StringComparison.OrdinalIgnoreCase);
        }

        static void CreateShortcut(string linkPath, string target, string workDir)
        {
            object shell = null, link = null;
            try
            {
                Type t = Type.GetTypeFromProgID("WScript.Shell");
                if (t == null) return;
                shell = Activator.CreateInstance(t);
                dynamic sh = shell;
                link = sh.CreateShortcut(linkPath);
                dynamic l = link;
                l.TargetPath = target;
                l.WorkingDirectory = workDir;
                l.Description = Cfg.AppName;
                l.IconLocation = Path.Combine(workDir, Cfg.GameExe) + ",0";
                l.Save();
            }
            catch { }
            finally
            {
                if (link != null && Marshal.IsComObject(link)) Marshal.FinalReleaseComObject(link);
                if (shell != null && Marshal.IsComObject(shell)) Marshal.FinalReleaseComObject(shell);
            }
        }
    }
}
