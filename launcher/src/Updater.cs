using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Runtime.ExceptionServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace TremorLauncher
{
    // ---------- data model (field names match the JSON keys exactly) ----------

    internal sealed class FileEntry
    {
        public string path;     // relative to the game folder, forward slashes
        public long size;
        public string sha256;   // lower-case hex
        public string url;      // GitHub release asset; empty for zero-byte files
        public string mode;     // "always" (default) or "seed" (only created if missing, never overwritten)
    }

    internal sealed class Manifest
    {
        public int schema;
        public string version;
        public string released;
        public string notes;
        public List<FileEntry> files = new List<FileEntry>();
    }

    internal sealed class LauncherInfo
    {
        public string version;
        public string sha256;
        public long size;
        public string url;
    }

    internal sealed class FileState
    {
        public long size;
        public long mtime;      // LastWriteTimeUtc ticks when the hash was taken
        public string sha;
    }

    /// <summary>What the launcher itself installed (so it only ever deletes its own files).</summary>
    internal sealed class State
    {
        public string version = "";
        public Dictionary<string, FileState> files = new Dictionary<string, FileState>(StringComparer.OrdinalIgnoreCase);
    }

    internal sealed class Plan
    {
        public Manifest M;
        public State St;
        public List<FileEntry> Download = new List<FileEntry>();
        public List<string> Delete = new List<string>();
        public long Bytes;
        public bool Empty { get { return Download.Count == 0 && Delete.Count == 0; } }
    }

    /// <summary>Shared progress numbers, written by worker threads and read by the UI timer.</summary>
    internal sealed class Progress
    {
        public volatile string Phase = "";
        public volatile string Current = "";
        public long BytesDone;
        public long BytesTotal;
        public int FilesDone;
        public int FilesTotal;

        public void Reset(string phase)
        {
            Phase = phase;
            Current = "";
            Interlocked.Exchange(ref BytesDone, 0);
            BytesTotal = 0;
            FilesDone = 0;
            FilesTotal = 0;
        }
    }

    // ---------- the updater ----------

    internal sealed class Updater
    {
        static readonly HttpClient Http;

        static Updater()
        {
            // Tls12 | Tls13 (the enum value for 1.3 doesn't exist on .NET Framework 4.8 headers)
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12 | (SecurityProtocolType)12288;
            ServicePointManager.DefaultConnectionLimit = 16;
            Http = new HttpClient(new HttpClientHandler { AllowAutoRedirect = true })
            {
                Timeout = TimeSpan.FromMinutes(2)   // time to response headers; body reads have their own stall timer
            };
            Http.DefaultRequestHeaders.UserAgent.ParseAdd("TremorRPGLauncher/" + Cfg.LauncherVersion);
        }

        // ----- manifest -----

        public async Task<Manifest> FetchManifestAsync(CancellationToken ct)
        {
            string json = await GetStringAsync(Cfg.ManifestUrl, ct).ConfigureAwait(false);
            Manifest m = Json.Parse<Manifest>(json);
            if (m == null || m.files == null || string.IsNullOrEmpty(m.version))
                throw new InvalidDataException("The update manifest is empty or damaged.");
            if (m.schema > 1)
                throw new InvalidDataException("This launcher is too old for the current release. Download the newest launcher from the releases page.");
            foreach (FileEntry f in m.files)
            {
                SafePath("C:\\x", f.path);                          // throws on anything unsafe
                if (f.size > 0) CheckUrl(f.url);
                if (f.size > 0 && (f.sha256 == null || f.sha256.Length != 64))
                    throw new InvalidDataException("Bad checksum in manifest for " + f.path);
            }
            return m;
        }

        static async Task<string> GetStringAsync(string url, CancellationToken ct)
        {
            using (HttpResponseMessage r = await Http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, ct).ConfigureAwait(false))
            {
                r.EnsureSuccessStatusCode();
                return await r.Content.ReadAsStringAsync().ConfigureAwait(false);
            }
        }

        // ----- state file -----

        static string StatePath(string root) { return Path.Combine(root, Cfg.StateDir, "state.json"); }

        public static State LoadState(string root)
        {
            var st = new State();
            try
            {
                string p = StatePath(root);
                if (File.Exists(p))
                {
                    State loaded = Json.Parse<State>(File.ReadAllText(p));
                    if (loaded != null)
                    {
                        st.version = loaded.version ?? "";
                        if (loaded.files != null)
                            foreach (var kv in loaded.files) st.files[kv.Key] = kv.Value;
                    }
                }
            }
            catch { }
            return st;
        }

        public static void SaveState(string root, State st)
        {
            try
            {
                string p = StatePath(root);
                Directory.CreateDirectory(Path.GetDirectoryName(p));
                string tmp = p + ".tmp";
                File.WriteAllText(tmp, Json.Write(st));
                if (File.Exists(p)) File.Replace(tmp, p, null); else File.Move(tmp, p);
            }
            catch { }
        }

        // ----- planning -----

        /// <summary>Compares the install against the manifest. Blocking; call from a worker thread.</summary>
        public Plan MakePlan(string root, Manifest m, bool fullVerify, Progress p, CancellationToken ct)
        {
            var plan = new Plan { M = m, St = LoadState(root) };
            p.Reset("Checking files");
            p.FilesTotal = m.files.Count;

            var wanted = new HashSet<string>(m.files.Select(f => f.path), StringComparer.OrdinalIgnoreCase);

            foreach (FileEntry f in m.files)
            {
                ct.ThrowIfCancellationRequested();
                p.Current = f.path;
                string full = SafePath(root, f.path);
                var fi = new FileInfo(full);
                bool ok = false;

                if (fi.Exists)
                {
                    if (f.mode == "seed")
                    {
                        ok = true;                                  // user-owned once created
                    }
                    else if (fi.Length == f.size)
                    {
                        if (f.size == 0)
                        {
                            ok = true;
                        }
                        else
                        {
                            FileState fs;
                            if (!fullVerify && plan.St.files.TryGetValue(f.path, out fs)
                                && fs.size == fi.Length && fs.mtime == fi.LastWriteTimeUtc.Ticks
                                && string.Equals(fs.sha, f.sha256, StringComparison.OrdinalIgnoreCase))
                            {
                                ok = true;                          // unchanged since we last hashed it
                            }
                            else
                            {
                                string h = HashFile(full, ct);
                                if (string.Equals(h, f.sha256, StringComparison.OrdinalIgnoreCase))
                                {
                                    ok = true;
                                    plan.St.files[f.path] = new FileState { size = fi.Length, mtime = fi.LastWriteTimeUtc.Ticks, sha = h };
                                }
                            }
                        }
                    }
                }

                if (!ok)
                {
                    plan.Download.Add(f);
                    plan.Bytes += f.size;
                }
                p.FilesDone++;
            }

            foreach (string rel in plan.St.files.Keys)
                if (!wanted.Contains(rel)) plan.Delete.Add(rel);   // we installed it, the new release dropped it

            return plan;
        }

        // ----- applying -----

        public async Task ApplyAsync(string root, Plan plan, Progress p, CancellationToken ct)
        {
            p.Reset("Downloading");
            p.BytesTotal = plan.Bytes;
            p.FilesTotal = plan.Download.Count;

            var stateLock = new object();
            Exception first = null;

            using (var lcts = CancellationTokenSource.CreateLinkedTokenSource(ct))
            using (var sem = new SemaphoreSlim(4))
            {
                var tasks = new List<Task>();
                foreach (FileEntry f in plan.Download.OrderByDescending(x => x.size))
                {
                    FileEntry file = f;
                    tasks.Add(Task.Run(async () =>
                    {
                        await sem.WaitAsync(lcts.Token).ConfigureAwait(false);
                        try
                        {
                            p.Current = file.path;
                            await FetchOneAsync(root, file, p, lcts.Token).ConfigureAwait(false);
                            var fi = new FileInfo(SafePath(root, file.path));
                            if (file.mode != "seed")           // seed files belong to the player: never track, never delete
                            {
                                lock (stateLock)
                                {
                                    plan.St.files[file.path] = new FileState { size = fi.Length, mtime = fi.LastWriteTimeUtc.Ticks, sha = file.sha256 };
                                }
                            }
                            Interlocked.Increment(ref p.FilesDone);
                        }
                        catch (Exception ex)
                        {
                            if (!(ex is OperationCanceledException)) Interlocked.CompareExchange(ref first, ex, null);
                            lcts.Cancel();
                            throw;
                        }
                        finally
                        {
                            sem.Release();
                        }
                    }));
                }

                try
                {
                    await Task.WhenAll(tasks).ConfigureAwait(false);
                }
                catch
                {
                    lock (stateLock) SaveState(root, plan.St);     // keep what did succeed
                    if (first != null) ExceptionDispatchInfo.Capture(first).Throw();
                    throw;
                }
            }

            foreach (string rel in plan.Delete)
            {
                try
                {
                    string full = SafePath(root, rel);
                    if (File.Exists(full))
                    {
                        File.SetAttributes(full, FileAttributes.Normal);
                        File.Delete(full);
                    }
                    plan.St.files.Remove(rel);
                    PruneEmptyDirs(root, Path.GetDirectoryName(full));
                }
                catch { }
            }

            plan.St.version = plan.M.version;
            SaveState(root, plan.St);
        }

        async Task FetchOneAsync(string root, FileEntry f, Progress p, CancellationToken ct)
        {
            string dest = SafePath(root, f.path);
            Directory.CreateDirectory(Path.GetDirectoryName(dest));

            if (f.size == 0)
            {
                File.WriteAllBytes(dest, new byte[0]);
                return;
            }
            await DownloadFileAsync(f.url, dest, f.size, f.sha256, p, ct).ConfigureAwait(false);
        }

        /// <summary>
        /// Downloads url to dest through dest + ".part", resuming an existing partial file,
        /// verifying size and SHA-256, then swapping it in. Retries transient failures.
        /// </summary>
        async Task DownloadFileAsync(string url, string dest, long size, string sha, Progress p, CancellationToken ct)
        {
            CheckUrl(url);
            string part = dest + ".part";

            for (int attempt = 1; ; attempt++)
            {
                long counted = 0;   // bytes this attempt added to the progress bar, rolled back on failure
                try
                {
                    long have = File.Exists(part) ? new FileInfo(part).Length : 0;
                    if (have > size) { File.Delete(part); have = 0; }

                    if (have < size)
                    {
                        using (var req = new HttpRequestMessage(HttpMethod.Get, url))
                        {
                            if (have > 0) req.Headers.Range = new RangeHeaderValue(have, null);
                            using (HttpResponseMessage resp = await Http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct).ConfigureAwait(false))
                            {
                                if (resp.StatusCode == HttpStatusCode.RequestedRangeNotSatisfiable)
                                {
                                    File.Delete(part);
                                    throw new IOException("Server refused the resume request; restarting the download.");
                                }
                                resp.EnsureSuccessStatusCode();

                                bool append = have > 0 && resp.StatusCode == HttpStatusCode.PartialContent;
                                if (!append) have = 0;
                                Interlocked.Add(ref p.BytesDone, have);
                                counted += have;

                                using (Stream src = await resp.Content.ReadAsStreamAsync().ConfigureAwait(false))
                                using (var dst = new FileStream(part, append ? FileMode.Append : FileMode.Create, FileAccess.Write, FileShare.None, 1 << 16, true))
                                using (var stall = new CancellationTokenSource())
                                using (stall.Token.Register(() => { try { resp.Dispose(); } catch { } }))
                                {
                                    var buf = new byte[1 << 16];
                                    while (true)
                                    {
                                        stall.CancelAfter(30000);            // no data for 30 s = dead connection
                                        int n = await src.ReadAsync(buf, 0, buf.Length, ct).ConfigureAwait(false);
                                        if (n == 0) break;
                                        await dst.WriteAsync(buf, 0, n, ct).ConfigureAwait(false);
                                        Interlocked.Add(ref p.BytesDone, n);
                                        counted += n;
                                    }
                                }
                            }
                        }
                    }
                    else
                    {
                        Interlocked.Add(ref p.BytesDone, have);              // finished .part left by an earlier run
                        counted += have;
                    }

                    long got = new FileInfo(part).Length;
                    if (got != size)
                        throw new IOException("Incomplete download of " + Path.GetFileName(dest) + " (" + got + " of " + size + " bytes).");

                    string h = await Task.Run(() => HashFile(part, ct), ct).ConfigureAwait(false);
                    if (!string.Equals(h, sha, StringComparison.OrdinalIgnoreCase))
                    {
                        File.Delete(part);
                        throw new IOException("Checksum mismatch for " + Path.GetFileName(dest) + ".");
                    }

                    if (File.Exists(dest))
                    {
                        File.SetAttributes(dest, FileAttributes.Normal);
                        File.Replace(part, dest, null);
                    }
                    else
                    {
                        File.Move(part, dest);
                    }
                    return;
                }
                catch (Exception) when (!ct.IsCancellationRequested && attempt < 4)
                {
                    Interlocked.Add(ref p.BytesDone, -counted);
                    await Task.Delay(1000 * attempt * attempt, ct).ConfigureAwait(false);
                }
            }
        }

        // ----- launcher self-update -----

        /// <summary>
        /// Checks the "launcher" release. If a newer launcher exists, downloads it, swaps it in
        /// (a running exe can be renamed on Windows) and returns true; the caller should restart.
        /// </summary>
        public async Task<bool> TrySelfUpdateAsync(CancellationToken ct)
        {
            try
            {
                LauncherInfo info = Json.Parse<LauncherInfo>(await GetStringAsync(Cfg.LauncherInfoUrl, ct).ConfigureAwait(false));
                Version remote;
                if (info == null || !Version.TryParse(info.version, out remote)) return false;
                if (remote <= Cfg.LauncherVersion) return false;

                string exe = Application.ExecutablePath;
                string tmp = exe + ".new";
                string old = exe + ".old";

                await DownloadFileAsync(info.url, tmp, info.size, info.sha256, new Progress(), ct).ConfigureAwait(false);

                try { if (File.Exists(old)) File.Delete(old); } catch { }
                File.Move(exe, old);
                try
                {
                    File.Move(tmp, exe);
                }
                catch
                {
                    File.Move(old, exe);                                    // put the working one back
                    throw;
                }
                return true;
            }
            catch (OperationCanceledException) { throw; }
            catch { return false; }                                         // never block the game on a launcher update
        }

        // ----- helpers -----

        public static string HashFile(string path, CancellationToken ct)
        {
            using (SHA256 sha = SHA256.Create())
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1 << 16, FileOptions.SequentialScan))
            {
                var buf = new byte[1 << 16];
                int n;
                while ((n = fs.Read(buf, 0, buf.Length)) > 0)
                {
                    ct.ThrowIfCancellationRequested();
                    sha.TransformBlock(buf, 0, n, null, 0);
                }
                sha.TransformFinalBlock(buf, 0, 0);
                var sb = new StringBuilder(64);
                foreach (byte b in sha.Hash) sb.Append(b.ToString("x2"));
                return sb.ToString();
            }
        }

        /// <summary>Only https://github.com/&lt;Owner&gt;/&lt;Repo&gt;/... URLs are ever downloaded.</summary>
        public static void CheckUrl(string url)
        {
            Uri u;
            if (string.IsNullOrEmpty(url) || !Uri.TryCreate(url, UriKind.Absolute, out u)
                || u.Scheme != Uri.UriSchemeHttps
                || !u.Host.Equals("github.com", StringComparison.OrdinalIgnoreCase)
                || !u.AbsolutePath.StartsWith("/" + Cfg.Owner + "/" + Cfg.Repo + "/", StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Refusing to download from an unexpected address: " + url);
        }

        /// <summary>Maps a manifest path to a full path, refusing anything that could escape the game folder.</summary>
        public static string SafePath(string root, string rel)
        {
            if (string.IsNullOrEmpty(rel) || rel.IndexOf(':') >= 0 || rel.StartsWith("/") || rel.StartsWith("\\"))
                throw new InvalidDataException("Unsafe path in manifest: " + rel);
            char sep = Path.DirectorySeparatorChar;
            string win = rel.Replace('/', sep);
            foreach (string seg in win.Split(sep))
                if (seg.Length == 0 || seg == "." || seg == "..")
                    throw new InvalidDataException("Unsafe path in manifest: " + rel);
            if (win.StartsWith(Cfg.StateDir + sep, StringComparison.OrdinalIgnoreCase)
                || win.StartsWith(Cfg.LauncherExe, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Manifest tries to touch launcher files: " + rel);

            string full = Path.GetFullPath(Path.Combine(root, win));
            string r = Path.GetFullPath(root).TrimEnd(sep) + sep;
            if (!full.StartsWith(r, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Unsafe path in manifest: " + rel);
            return full;
        }

        static void PruneEmptyDirs(string root, string dir)
        {
            char sep = Path.DirectorySeparatorChar;
            string r = Path.GetFullPath(root).TrimEnd(sep);
            while (!string.IsNullOrEmpty(dir))
            {
                string d = Path.GetFullPath(dir).TrimEnd(sep);
                if (d.Length <= r.Length || !d.StartsWith(r, StringComparison.OrdinalIgnoreCase)) break;
                if (Directory.Exists(d) && !Directory.EnumerateFileSystemEntries(d).Any())
                    Directory.Delete(d);
                else
                    break;
                dir = Path.GetDirectoryName(d);
            }
        }

        public static bool GameRunning(string root)
        {
            string target = Path.Combine(root, Cfg.GameExe);
            foreach (Process p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(Cfg.GameExe)))
            {
                try
                {
                    if (string.Equals(p.MainModule.FileName, target, StringComparison.OrdinalIgnoreCase)) return true;
                }
                catch { }
                finally { p.Dispose(); }
            }
            return false;
        }
    }
}
