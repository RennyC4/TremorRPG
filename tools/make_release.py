#!/usr/bin/env python3
"""
Tremor RPG release publisher.

Scans the game folder, builds manifest.json (path, size, SHA-256, download URL per file) and
publishes it as a GitHub release. Only files that changed since the previous release are uploaded:
every file is stored once as a content-addressed asset (<sha256 prefix>-<name>), and unchanged
files keep pointing at the asset from the release that first uploaded them.

Requires: Python 3.8+, the GitHub CLI (`gh`, already logged in: `gh auth login`,
or GH_TOKEN set - that is how .github/workflows/release.yml runs it in CI,
with the repo root as GAME_ROOT and progs compiled fresh from data/dev/src).

    python make_release.py C:\\TremorRPG --repo YourUser/TremorRPG --version 2026.12.12 --notes-file notes.txt

The main release is created as a DRAFT and only published (as "latest") after
every asset and manifest.json are uploaded, so the launcher can never fetch a
manifest that points at assets that are not there yet. Re-running the same
version resumes: assets already uploaded at the right size are skipped.

GAME_ROOT is the folder that contains tremorrpg.exe and data\\ .
Use --dry-run to build the manifest and see what would be uploaded without touching GitHub.

NEVER delete old releases: older manifests' files live in them and players still download from there.
"""
import argparse
import datetime
import fnmatch
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

# Patterns are matched with fnmatch against the path relative to GAME_ROOT (forward slashes);
# "*" also matches "/", so "data/dev/*" excludes everything below data/dev.
DEFAULT_EXCLUDES = [
    "data/dev/*",            # sources, tools, backups
    "data/user.cfg", "user.cfg",   # your personal settings
    "data/chr/*",            # character saves
    "data/data/chr/*",       # character saves, guilds, banks, friends, admin list (the game's chr folder)
    "data/data/sparms",      # FTE save-parms scratch file
    # Personal/operator files the game writes into its fopen sandbox
    # (data/data/): a release built from a played-in folder must never
    # ship them. lastlogin holds the account login TOKEN (cl_login.qc),
    # chatlog holds whispers/history (cl_chat.qc), admins/banned are
    # the operator lists (sv_admin.qc), editor_backups are local
    # terrain snapshots (csaddon). Bare names too, in case a build
    # folder keeps them at the root.
    "data/data/lastlogin*", "lastlogin*", "data/lastlogin*",
    "data/data/chatlog", "chatlog", "data/chatlog",
    "data/data/admins.txt", "admins.txt", "data/admins.txt",
    "data/data/banned.txt", "banned.txt", "data/banned.txt",
    "data/data/banned.tmp", "banned.tmp",
    "data/data/editor_backups/*", "editor_backups/*", "data/editor_backups/*",
    "__pycache__/*", "*/__pycache__/*", "*.pyc",
    "data/csprogsvers/*",    # FTE's csprogs download cache (generated)
    "*.lno",                 # compiler line-number files
    "*.pfx", "qkey", "*/qkey", "installed.lst", "conhistory.txt", "*.exe.db",
    "fteqwsv64.exe", "server_*.bat", "README.md", "launcher/*", "tools/*", ".github/*",
    "data/screenshots/*",
    "data/downloads/*",
    "data/demos/*",
    "*.bsp.json", "*.bsp.geometry.obj", "*.bsp.lm_*.png",  # qbsp/light sidecars, never loaded by the game
    "data/data/area_ents/*",  # editor shadow ents: shipping these would override the seed ents for every player
    "tremor.service", "CONTROLLER.md", "SERVER-DEPLOY.md",  # server/dev docs, not player files
    "*.log", "*.part", "*.bak", "*.tmp",
    "fte.cfg", "*/fte.cfg", "config.cfg", "*/config.cfg",
    ".git", ".git/*", "*/.git/*", ".gitignore", "*/.gitignore", ".gitattributes",
    ".launcher/*", "*/.launcher/*",
    "release-out/*",
    "TremorRPGLauncher.exe*",
    "*_backup_*",
    "Thumbs.db", "*/Thumbs.db", ".DS_Store", "*/.DS_Store",
]

# Shipped only if missing on the player's PC, never overwritten afterwards.
DEFAULT_SEED = []

MAX_ASSETS_PER_RELEASE = 900          # GitHub's hard limit is 1000 per release
UPLOAD_BATCH = 15                     # files per `gh release upload` call (keeps the command line short)
MAX_ASSET_BYTES = 2 * 1024 ** 3 - 1   # GitHub's per-asset limit is 2 GiB


def matches(rel, patterns):
    return any(fnmatch.fnmatch(rel, p) for p in patterns)


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def safe_asset_name(sha, rel):
    base = os.path.basename(rel)
    base = re.sub(r"[^A-Za-z0-9._-]", "_", base)
    return "%s-%s" % (sha[:12], base)


def run_gh(*args, capture=False, check=True):
    cmd = ["gh"] + list(args)
    return subprocess.run(cmd, check=check, text=True, capture_output=capture)


def fetch_previous_manifest(repo, explicit):
    if explicit:
        with open(explicit, "r", encoding="utf-8") as f:
            return json.load(f)
    url = "https://github.com/%s/releases/latest/download/manifest.json" % repo
    try:
        with urllib.request.urlopen(url, timeout=30) as r:
            return json.loads(r.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        if e.code == 404:
            print("No previous manifest found: treating this as the first release.")
            return None
        raise
    except Exception as e:  # private repo, offline...
        print("Could not fetch the previous manifest (%s). Pass --prev manifest.json to reuse old uploads;"
              " otherwise everything is uploaded again." % e)
        return None


def release_assets(repo, tag):
    """Returns {asset name: size} for an existing release, or None if the release doesn't exist."""
    r = run_gh("release", "view", tag, "--repo", repo, "--json", "assets", capture=True, check=False)
    if r.returncode != 0:
        return None
    return {a["name"]: a["size"] for a in json.loads(r.stdout).get("assets", [])}


def ensure_release(repo, tag, title, notes, latest):
    if release_assets(repo, tag) is not None:
        return
    args = ["release", "create", tag, "--repo", repo, "--title", title, "--notes", notes]
    # Main release starts as a draft: it must not become "latest" (where the
    # launcher looks for manifest.json) until all assets are uploaded.
    # Extra-file chunk releases are prereleases so they never become latest.
    args.append("--draft" if latest else "--prerelease")
    run_gh(*args)


def stage(src, staging_dir, name):
    dst = os.path.join(staging_dir, name)
    if os.path.exists(dst):
        os.remove(dst)
    try:
        os.link(src, dst)             # no extra disk space on the same volume
    except OSError:
        shutil.copy2(src, dst)
    return dst


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("game_root")
    ap.add_argument("--repo", required=True, help="OWNER/REPO")
    ap.add_argument("--version", required=True, help="e.g. 2026.12.12 (also the tag: v<version>)")
    ap.add_argument("--notes-file", help="plain-text release notes shown in the launcher")
    ap.add_argument("--prev", help="previous manifest.json (default: download from the latest release)")
    ap.add_argument("--exclude", action="append", default=[], help="extra exclude pattern (repeatable)")
    ap.add_argument("--seed", action="append", default=[], help="extra 'create only if missing' pattern")
    ap.add_argument("--out", default="release-out", help="where manifest.json is written")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()

    root = os.path.abspath(a.game_root)
    if not os.path.isfile(os.path.join(root, "tremorrpg.exe")):
        sys.exit("%s does not contain tremorrpg.exe: is GAME_ROOT right?" % root)

    excludes = DEFAULT_EXCLUDES + a.exclude
    seeds = DEFAULT_SEED + a.seed
    notes = ""
    if a.notes_file:
        with open(a.notes_file, "r", encoding="utf-8") as f:
            notes = f.read().strip()

    # ---- scan ----
    found = []
    out_abs = os.path.abspath(a.out)
    for dirpath, dirnames, filenames in os.walk(root):
        for fn in filenames:
            full = os.path.join(dirpath, fn)
            if os.path.abspath(full).startswith(out_abs + os.sep):
                continue            # never ship our own output (manifest.json is rewritten after hashing)
            rel = os.path.relpath(full, root).replace(os.sep, "/")
            if matches(rel, excludes):
                continue
            found.append((rel, full))
    found.sort()

    # Refuse to publish a release that is missing the files players need to see the world.
    # (A stale/incomplete game folder here is how players end up with no windmills/towns.)
    REQUIRED = [
        "tremorrpg.exe", "data/csprogs.dat", "data/menu.dat", "data/qwprogs.dat",
        "data/world.pk3", "data/world2.pk3", "data/world3.pk3", "data/world4.pk3", "data/wargames.pk3",
        "data/bsps/windmill.bsp", "data/bsps/aetherion.bsp",
        "data/bsps/dunewatch.bsp", "data/bsps/frosthaven.bsp", "data/bsps/town1.bsp",
        "data/area_ents/elderfen/structs.ent", "data/area_ents/elderfen/trees.ent",
        "data/area_ents/elderfen/monsters.ent", "data/area_ents/elderfen/decor.ent",
        "data/area_ents/elderfen/dusk.ent", "data/area_ents/elderfen/herbs.ent",
        "data/area_ents/elderfen/stable.ent", "data/area_ents/elderfen/wargames.ent",
        "data/area_ents/elderfen/mining.ent", "data/area_ents/elderfen/fish.ent",
        "data/area_ents/elderfen/bonfires.ent",
        "data/CREDITS.md",  # licensing manifest ships with the game
    ]
    # Defence in depth: even if an exclude pattern above is edited
    # away, never publish a manifest containing personal/operator
    # files (login token, chat log, admin/ban lists, saves).
    PERSONAL = ("lastlogin", "chatlog", "admins.txt", "banned.txt",
                "editor_backups/", "/chr/", "user.cfg")
    leaked = [rel for rel, _ in found
              if any(tok in rel for tok in PERSONAL)]
    if leaked:
        sys.exit("Refusing to publish: personal/operator files would ship:\n  %s"
                 % "\n  ".join(leaked))
    have = {rel for rel, _ in found}
    missing = [r for r in REQUIRED if r not in have]
    if missing:
        sys.exit("Refusing to publish: required game files missing from %s:\n  %s"
                 % (root, "\n  ".join(missing)))
    print("Hashing %d files..." % len(found))

    def hash_one(item):
        rel, full = item
        return rel, full, os.path.getsize(full), sha256_of(full)

    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as ex:
        hashed = list(ex.map(hash_one, found))

    too_big = [r for r, _, s, _ in hashed if s > MAX_ASSET_BYTES]
    if too_big:
        sys.exit("These files exceed GitHub's 2 GiB asset limit, split or exclude them:\n  " + "\n  ".join(too_big))

    # ---- what is already uploaded ----
    prev = fetch_previous_manifest(a.repo, a.prev)
    url_by_sha = {}
    if prev:
        for f in prev.get("files", []):
            if f.get("url") and f.get("sha256"):
                url_by_sha[f["sha256"]] = f["url"]

    main_tag = "v" + a.version
    new_assets = {}   # sha -> (asset name, source path, size)
    for rel, full, size, sha in hashed:
        if size == 0 or sha in url_by_sha or sha in new_assets:
            continue
        new_assets[sha] = (safe_asset_name(sha, rel), full, size)

    shas = sorted(new_assets, key=lambda s: new_assets[s][0])
    chunks = [shas[i:i + MAX_ASSETS_PER_RELEASE] for i in range(0, len(shas), MAX_ASSETS_PER_RELEASE)] or [[]]
    tag_for_chunk = [main_tag if i == 0 else "%s-data%d" % (main_tag, i + 1) for i in range(len(chunks))]

    new_bytes = sum(new_assets[s][2] for s in shas)
    print("Files: %d | new/changed to upload: %d (%.1f MB) | reused from earlier releases: %d"
          % (len(hashed), len(shas), new_bytes / 1048576.0, len(hashed) - len(shas)
             - sum(1 for _, _, s, _ in hashed if s == 0)))

    for sha in shas:
        name, _, _ = new_assets[sha]
        tag = tag_for_chunk[next(i for i, c in enumerate(chunks) if sha in c)]
        url_by_sha[sha] = "https://github.com/%s/releases/download/%s/%s" % (a.repo, tag, name)

    # ---- manifest ----
    files = []
    for rel, full, size, sha in hashed:
        entry = {"path": rel, "size": size, "sha256": sha, "url": url_by_sha.get(sha, "") if size else ""}
        if matches(rel, seeds):
            entry["mode"] = "seed"
        files.append(entry)

    manifest = {
        "schema": 1,
        "version": a.version,
        "released": datetime.date.today().isoformat(),
        "notes": notes,
        "files": files,
    }
    os.makedirs(a.out, exist_ok=True)
    manifest_path = os.path.join(a.out, "manifest.json")
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=1)
    print("Wrote %s" % manifest_path)

    if a.dry_run:
        for sha in shas[:20]:
            print("  would upload", new_assets[sha][0])
        if len(shas) > 20:
            print("  ... and %d more" % (len(shas) - 20))
        print("Dry run: nothing uploaded.")
        return

    # ---- upload (assets first, manifest last, so players never see a manifest that points at nothing) ----
    staging = os.path.join(os.path.dirname(root), ".release-staging")
    os.makedirs(staging, exist_ok=True)
    try:
        for chunk, tag in zip(chunks, tag_for_chunk):
            is_main = tag == main_tag
            ensure_release(a.repo, tag,
                           "Tremor RPG %s" % a.version if is_main else "Tremor RPG %s (extra files)" % a.version,
                           (notes or "Tremor RPG " + a.version) if is_main else "Additional files for " + main_tag,
                           latest=is_main)
            existing = release_assets(a.repo, tag) or {}
            todo = [s for s in chunk
                    if existing.get(new_assets[s][0]) != new_assets[s][2]]     # skip what already uploaded OK
            print("%s: uploading %d file(s), %d already there" % (tag, len(todo), len(chunk) - len(todo)))
            for i in range(0, len(todo), UPLOAD_BATCH):
                batch = todo[i:i + UPLOAD_BATCH]
                staged = [stage(new_assets[s][1], staging, new_assets[s][0]) for s in batch]
                run_gh("release", "upload", tag, "--repo", a.repo, "--clobber", *staged)
                for p in staged:
                    os.remove(p)
                print("  %d/%d" % (min(i + UPLOAD_BATCH, len(todo)), len(todo)))

        run_gh("release", "upload", main_tag, "--repo", a.repo, "--clobber", manifest_path)
        # Everything is up: publish the draft as the 'latest' release (the
        # manifest is fetched from /releases/latest). Also refreshes
        # title/notes when re-running an existing version.
        run_gh("release", "edit", main_tag, "--repo", a.repo,
               "--draft=false", "--latest", "--prerelease=false",
               "--title", "Tremor RPG %s" % a.version,
               "--notes", notes or "Tremor RPG " + a.version)
    finally:
        shutil.rmtree(staging, ignore_errors=True)

    print("Done. Players will pick up %s the next time they open the launcher." % a.version)


if __name__ == "__main__":
    main()
