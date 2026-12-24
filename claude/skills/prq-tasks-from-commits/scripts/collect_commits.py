#!/usr/bin/env python3
"""Collect commits from every git repository inside a folder.

Emits structured JSON so the caller can reason about what was built without
running git by hand for each repo. File-level stats are included because they
are the strongest signal for grouping commits into features and for judging how
much work a change actually represents.

Usage:
    python3 collect_commits.py [FOLDER] [--days 7] [--author ana@example.com]
                               [--out commits.json] [--branch-scope all|current]
"""

import argparse
import json
import os
import subprocess
import sys
from datetime import datetime, timedelta, timezone

REC = "\x1e"  # record separator between commits
FLD = "\x1f"  # field separator within a commit header

SKIP_DIRS = {"node_modules", "vendor", "venv", ".venv", "dist", "build", "target", "__pycache__"}

# Generated or vendored paths pollute the file list and distort line counts.
NOISE_SUFFIXES = (
    "package-lock.json", "yarn.lock", "composer.lock", "pnpm-lock.yaml",
    "poetry.lock", "Gemfile.lock", "go.sum", "Cargo.lock",
)
NOISE_DIRS = ("node_modules/", "vendor/", "dist/", "build/", ".min.js", ".min.css")


def find_repos(root, max_depth=4):
    """Find git repos at or below root. Does not descend into a repo once found."""
    root = os.path.abspath(root)
    if not os.path.isdir(root):
        sys.exit(f"Not a directory: {root}")
    if os.path.isdir(os.path.join(root, ".git")):
        return [root]

    repos = []
    for dirpath, dirnames, _ in os.walk(root):
        depth = dirpath[len(root):].count(os.sep)
        if depth >= max_depth:
            dirnames[:] = []
            continue
        if ".git" in dirnames:
            repos.append(dirpath)
            dirnames[:] = []
            continue
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and d not in SKIP_DIRS]
    return sorted(repos)


def is_noise(path):
    return path.endswith(NOISE_SUFFIXES) or any(n in path for n in NOISE_DIRS)


def git(repo, *args, stdin=None, timeout=None):
    try:
        res = subprocess.run(
            ["git", "-C", repo, *args],
            capture_output=True, text=True, errors="replace", input=stdin, timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return "", "timed out"
    return (res.stdout, None) if res.returncode == 0 else (
        "", next((l.strip() for l in res.stderr.splitlines() if l.strip()), "failed")[:160])


def out(repo, *args, **kw):
    """git(), when only the output matters."""
    return git(repo, *args, **kw)[0]


def fetch_remotes(repo, timeout=90):
    """Bring remote-tracking refs up to date before scanning.

    A local clone can easily be behind: work pushed from another machine, or a
    colleague's branch, is invisible until fetched. Scanning stale refs silently
    under-reports the week, which is the one failure this tool must not have.

    Never fatal — a missing network should degrade to a local scan with a warning,
    not stop the run.
    """
    remotes = out(repo, "remote").split()
    if not remotes:
        return {"remotes": [], "fetched": False, "reason": "no remote configured"}

    _, err = git(repo, "fetch", "--all", "--prune", "--quiet", timeout=timeout)
    if err:
        return {"remotes": remotes, "fetched": False, "reason": err}
    return {"remotes": remotes, "fetched": True}


def unpushed_shas(repo):
    """Commits reachable from no remote-tracking ref: work that exists only here."""
    return {l.strip() for l in out(repo, "rev-list", "--all", "--not", "--remotes").splitlines() if l.strip()}


def select_shas(repo, cutoff, date_basis, author, branch_scope):
    """Phase 1: find which commits fall in the window.

    Deliberately avoids --since. git treats a date bound as a traversal stop, so a
    single old commit sitting on top of newer ones hides everything behind it — and
    silently missing a week of work is far worse than a slow scan. Listing dates
    without --numstat is cheap even on large repos, so we filter exactly, here.

    Author date is the default basis because a rebase rewrites committer dates, and
    filtering on those would resurface months-old work as newly done.
    """
    cmd = ["log", "--no-merges", "--format=%H %aI %cI"]
    if branch_scope == "all":
        cmd.insert(1, "--all")
    if author:
        cmd.append(f"--author={author}")

    shas = []
    for line in out(repo, *cmd).splitlines():
        bits = line.split()
        if len(bits) != 3:
            continue
        sha, adate, cdate = bits
        basis = adate if date_basis == "author" else cdate
        try:
            if datetime.fromisoformat(basis) >= cutoff:
                shas.append(sha)
        except ValueError:
            continue
    return shas


def collect_repo(repo, cutoff, date_basis="author", author=None,
                 branch_scope="all", max_files=40, unpushed=frozenset()):
    shas = select_shas(repo, cutoff, date_basis, author, branch_scope)
    if not shas:
        return []

    # Phase 2: full detail, but only for the commits we actually selected.
    fmt = REC + FLD.join(["%H", "%aI", "%cI", "%an", "%ae", "%s", "%b"]) + FLD
    raw = out(repo, "log", "--no-walk", "--stdin", "--numstat", f"--format={fmt}",
              stdin="\n".join(shas) + "\n")
    commits = []

    for chunk in raw.split(REC):
        if not chunk.strip():
            continue
        parts = chunk.split(FLD)
        if len(parts) < 8:
            continue
        sha, adate, cdate, name, email, subject, body = parts[:7]

        files, added, deleted = [], 0, 0
        for line in parts[7].splitlines():
            line = line.strip()
            if not line:
                continue
            cols = line.split("\t")
            if len(cols) != 3:
                continue
            a, d, path = cols
            a = int(a) if a.isdigit() else 0
            d = int(d) if d.isdigit() else 0
            if is_noise(path):
                continue
            added += a
            deleted += d
            files.append({"path": path, "added": a, "deleted": d})

        files.sort(key=lambda f: f["added"] + f["deleted"], reverse=True)
        truncated = max(0, len(files) - max_files)

        commits.append({
            "sha": sha[:10],
            "date": adate,
            "committed": cdate,
            "author": name.strip(),
            "email": email.strip(),
            "subject": subject.strip(),
            "body": body.strip()[:2000],
            "stats": {"files": len(files), "added": added, "deleted": deleted},
            "files": files[:max_files],
            # Every touched file was a lockfile or vendored path: almost certainly
            # housekeeping that should not become a task.
            **({"noise_only": True} if not files else {}),
            **({"files_omitted": truncated} if truncated else {}),
            **({"rebased": True} if adate[:10] != cdate[:10] else {}),
            # Committed locally but on no remote: may still be in flight.
            **({"unpushed": True} if sha in unpushed else {}),
        })

    commits.sort(key=lambda c: c["date"])
    return commits


def main():
    ap = argparse.ArgumentParser(description="Collect recent commits from repos in a folder.")
    ap.add_argument("folder", nargs="?", default=os.path.expanduser("~/Projects/cereza"),
                    help="Folder containing repos (default: ~/Projects/cereza)")
    ap.add_argument("--days", type=int, default=7, help="How many days back (default: 7)")
    ap.add_argument("--author", help="Filter by author name or email substring")
    ap.add_argument("--branch-scope", choices=["all", "current"], default="all",
                    help="Scan all branches (default) or only the checked-out one")
    ap.add_argument("--date-basis", choices=["author", "committer"], default="author",
                    help="Which date defines the window (default: author, survives rebases)")
    ap.add_argument("--max-files", type=int, default=40, help="Max files listed per commit")
    ap.add_argument("--no-fetch", action="store_true",
                    help="Skip fetching remotes; scan the local clone as-is (offline)")
    ap.add_argument("--fetch-timeout", type=int, default=90,
                    help="Seconds to allow per repo fetch (default: 90)")
    ap.add_argument("--out", help="Write JSON here instead of stdout")
    args = ap.parse_args()

    cutoff = datetime.now(timezone.utc) - timedelta(days=args.days)

    repos = find_repos(args.folder)
    if not repos:
        sys.exit(f"No git repositories found under {os.path.abspath(args.folder)}")

    out_repos, total, seen = [], 0, set()
    stale = []
    for repo in repos:
        remote = {"fetched": False, "reason": "skipped (--no-fetch)"} if args.no_fetch \
            else fetch_remotes(repo, timeout=args.fetch_timeout)
        if not remote.get("fetched") and remote.get("remotes"):
            stale.append(f"{os.path.basename(repo)} ({remote.get('reason')})")

        # Without a remote, "unpushed" is meaningless — every commit would be flagged
        # and the skill would wrongly read the whole week as unfinished work.
        unpushed = unpushed_shas(repo) if remote.get("remotes") else frozenset()

        commits = collect_repo(repo, cutoff, args.date_basis, args.author,
                               args.branch_scope, args.max_files, unpushed)
        commits = [commit for commit in commits if commit["sha"] not in seen]
        seen.update(commit["sha"] for commit in commits)
        total += len(commits)
        out_repos.append({
            "name": os.path.basename(repo),
            "path": repo,
            "remote": remote,
            "commit_count": len(commits),
            "commits": commits,
        })

    payload = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "folder": os.path.abspath(args.folder),
        "days": args.days,
        "cutoff": cutoff.isoformat(),
        "date_basis": args.date_basis,
        "fetched_remotes": not args.no_fetch,
        "author_filter": args.author,
        "branch_scope": args.branch_scope,
        "repos_found": len(repos),
        "total_commits": total,
        "repos": out_repos,
    }

    text = json.dumps(payload, indent=2, ensure_ascii=False)
    if args.out:
        with open(args.out, "w", encoding="utf-8") as fh:
            fh.write(text)
        empties = [r["name"] for r in out_repos if r["commit_count"] == 0]
        nup = sum(1 for r in out_repos for c in r["commits"] if c.get("unpushed"))
        print(f"{total} commits across {len(repos)} repos (last {args.days} days) -> {args.out}")
        if empties:
            print(f"No commits in: {', '.join(empties)}")
        if nup:
            print(f"{nup} commit(s) exist only locally and are not on any remote")
        if stale:
            print("WARNING: could not fetch, so these were scanned from a possibly "
                  "stale clone and recent work may be missing:")
            for s_ in stale:
                print(f"  - {s_}")
    else:
        print(text)


if __name__ == "__main__":
    main()
