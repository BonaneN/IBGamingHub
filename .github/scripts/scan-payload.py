#!/usr/bin/env python3
"""Fails (exit 1) if the hidden-payload malware is in this repo.

  python3 .github/scripts/scan-payload.py                 scan the checked-out files
  python3 .github/scripts/scan-payload.py --history       also scan every commit on every branch
  python3 .github/scripts/scan-payload.py --rev <commit>  scan a commit's files without checking it out (used by deploy.sh)

It looks for: code hidden behind long runs of tabs/spaces, the loader's global[...] markers, `node` + `api.js`
in scripts, fake .lfk/.lkf "font" files, and VS Code tasks that run by themselves when a folder is opened.
"""
import hashlib, re, subprocess, sys

# Marker strings are assembled at runtime so this file never contains them literally.
MARKERS = [("global['" + m + "']").encode() for m in ("!", "_V", "_H")]
TABS = re.compile(rb"\t{20,}[ \t]*\S")
SPACES = re.compile(rb" {200,}\S")
NODE_API = re.compile(rb"node\s+(\./)?api\.js")
AUTORUN = re.compile(rb"\"runOn\"\s*:\s*\"folder" + b"Open\"")
AUTO_TASKS = b"allowAutomatic" + b"Tasks"
BAD_NAMES = re.compile(r"\.(lfk|lkf)$")
SKIP = re.compile(r"(^|/)(node_modules|venv|\.venv|site-packages|\.dart_tool|Pods)/")
# Reviewed files that mention the markers on purpose (sha256 of their exact content).
ALLOW = {
    "bbde88bcf6a65568668edf5e6b740c57bdc75ec341b08a719f05377634bc87fa",  # buildLynk docs/decision-log.md (incident write-up)
    "991d912b9d59166a5d89c71bbd52477c221c6366d9a457adbb6a48ae2a0372f0",  # buildLynk scripts/check-hidden-code.mjs (detector)
}


def git(*args):
    return subprocess.run(["git", *args], capture_output=True).stdout


def findings(data, name):
    hits = []
    if BAD_NAMES.search(name):
        hits.append("fake .lfk/.lkf file")
    if b"\x00" in data[:8192]:
        return hits
    if TABS.search(data):
        hits.append("code hidden behind tabs")
    if SPACES.search(data):
        hits.append("code hidden behind spaces")
    if any(m in data for m in MARKERS):
        hits.append("malware loader marker")
    if NODE_API.search(data):
        hits.append("runs node + api" ".js")
    if ".vscode/" in "/" + name and (AUTORUN.search(data) or AUTO_TASKS in data):
        hits.append("VS Code auto-run task/setting")
    return hits


def allowed(data):
    h = hashlib.sha256(data).hexdigest()
    return h in ALLOW


def scan_files(rev=None):
    out = []
    if rev:
        names = git("ls-tree", "-r", "-z", "--name-only", rev).split(b"\0")
    else:
        names = git("ls-files", "-z").split(b"\0")
    for raw in names:
        name = raw.decode("utf-8", "replace")
        if not name or SKIP.search(name):
            continue
        data = git("show", f"{rev}:{name}") if rev else open(name, "rb").read() if _isfile(name) else b""
        hits = findings(data, name)
        if hits and not allowed(data):
            out.append(f"{rev or 'files'}: {name}: {', '.join(hits)}")
    return out


def _isfile(p):
    import os
    return os.path.isfile(p) and not os.path.islink(p) and os.path.getsize(p) < 5_000_000


def scan_history():
    out = []
    seen = set()
    blobs = git("rev-list", "--all", "--objects").decode("utf-8", "replace").splitlines()
    for line in blobs:
        parts = line.split(" ", 1)
        if len(parts) != 2 or parts[0] in seen:
            continue
        sha, name = parts
        seen.add(sha)
        if SKIP.search(name):
            continue
        if git("cat-file", "-t", sha).strip() != b"blob":
            continue
        data = git("cat-file", "blob", sha)
        hits = findings(data, name)
        if hits and not allowed(data):
            commit = git("log", "--all", "-1", "--format=%h %ad %an", "--date=short", "--find-object=" + sha).decode().strip()
            out.append(f"history: {name} (first seen {commit}): {', '.join(hits)}")
    return out


def main():
    args = sys.argv[1:]
    rev = args[args.index("--rev") + 1] if "--rev" in args else None
    problems = scan_files(rev)
    if "--history" in args:
        problems += scan_history()
    if problems:
        print("PAYLOAD FOUND - do not merge, deploy or run npm here:")
        for p in problems:
            print("  " + p)
        return 1
    print("payload scan: clean" + (f" ({rev})" if rev else "") + (" incl. full history" if "--history" in args else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
