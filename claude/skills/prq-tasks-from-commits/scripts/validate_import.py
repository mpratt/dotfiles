#!/usr/bin/env python3
"""Validate a PRQ import file before handing it to the user.

The file mixes new tasks and updates to existing ones. Which is which is decided
per entry by the `key` field: a UUID targets a task that already exists and updates
only the fields present, anything else creates a new task. This script checks each
entry against whichever set of rules applies, plus the shared limits, so the import
is not rejected after the fact.

Mechanical problems only. Whether a match was the *right* task, or a difficulty is
sensible, is the reviewer's job.

Usage:
    python3 validate_import.py prq-tareas.json
"""

import argparse
import json
import os
import re
import sys

MAX_TASKS = 500
MAX_FILE_MB = 5
MAX_TITLE = 255
MAX_DESC = 5000
MAX_SUBTASK_DESC = 150
MAX_DEPS = 50

PRIORITIES = {"Normal", "Alta", "Baja"}
UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", re.I)

# Setting these on an update entry replaces what is already in PRQ.
OVERWRITING = ("title", "description", "priority", "difficulty", "state", "assignee", "deadline")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("file")
    ap.add_argument("--strict", action="store_true",
                    help="Exit non-zero on warnings as well as errors")
    args = ap.parse_args()

    errors, warnings = [], []

    size_mb = os.path.getsize(args.file) / (1024 * 1024)
    if size_mb > MAX_FILE_MB:
        errors.append(f"File is {size_mb:.1f} MB, over the {MAX_FILE_MB} MB limit")

    try:
        with open(args.file, encoding="utf-8") as fh:
            data = json.load(fh)
    except json.JSONDecodeError as e:
        sys.exit(f"INVALID JSON: {e}")

    tasks = data.get("tasks")
    if not isinstance(tasks, list):
        sys.exit("Missing top-level 'tasks' array")
    if len(tasks) > MAX_TASKS:
        errors.append(f"{len(tasks)} tasks, over the {MAX_TASKS} limit")

    keys = set()
    n_new = n_upd = 0

    for t in tasks:
        if not isinstance(t, dict):
            errors.append("Task entry is not an object")
            continue

        label = str(t.get("title") or t.get("key") or "<unnamed>")
        label = label[:42] + "…" if len(label) > 42 else label

        key = t.get("key")
        if key is not None:
            if not isinstance(key, str) or not key.strip():
                errors.append(f"[{label}] key must be a non-empty string")
            elif key in keys:
                errors.append(f"Duplicate key '{key}' — keys must be unique within the file")
            keys.add(key)

        is_update = isinstance(key, str) and bool(UUID_RE.match(key))

        if is_update:
            n_upd += 1
            touched = [f for f in OVERWRITING if f in t]
            if touched:
                warnings.append(
                    f"[{label}] update sets {', '.join(touched)} — this replaces what is "
                    "already in PRQ. Send only the fields you mean to change."
                )
            if not any(f in t for f in (*OVERWRITING, "subtasks", "dependsOn",
                                        "contributors", "subscribers", "comments",
                                        "attachments")):
                errors.append(f"[{label}] update entry has only a key; nothing would change")
        else:
            n_new += 1
            if not t.get("title"):
                errors.append(f"[{label}] 'title' is required to create a task")

        title = t.get("title", "")
        if len(title) > MAX_TITLE:
            errors.append(f"[{label}] title is {len(title)} chars (max {MAX_TITLE})")

        desc = t.get("description")
        if desc is not None and len(desc) > MAX_DESC:
            errors.append(f"[{label}] description is {len(desc)} chars (max {MAX_DESC})")

        pr = t.get("priority")
        if pr is not None and pr not in PRIORITIES:
            warnings.append(
                f"[{label}] priority '{pr}' not in {sorted(PRIORITIES)}; "
                "PRQ falls back to the default and warns"
            )

        diff = t.get("difficulty")
        if diff is not None and (not isinstance(diff, int) or isinstance(diff, bool)
                                 or not 1 <= diff <= 5):
            errors.append(f"[{label}] difficulty must be an integer 1-5, got {diff!r}")

        subs = t.get("subtasks")
        if subs is not None and not isinstance(subs, list):
            errors.append(f"[{label}] subtasks must be a list")
            subs = []
        for s in subs or []:
            if not isinstance(s, dict) or not s.get("title"):
                errors.append(f"[{label}] every subtask needs a title")
                continue
            sd = s.get("description")
            if sd is not None and len(sd) > MAX_SUBTASK_DESC:
                errors.append(
                    f"[{label}] subtask '{str(s['title'])[:40]}' description is "
                    f"{len(sd)} chars (max {MAX_SUBTASK_DESC})"
                )

        deps = t.get("dependsOn") or []
        if len(deps) > MAX_DEPS:
            errors.append(f"[{label}] {len(deps)} dependencies (max {MAX_DEPS})")

        state = t.get("state")
        if isinstance(state, str) and state.strip().lower() in {"cerrada", "cerrado", "closed"}:
            errors.append(f"[{label}] a closed state is rejected on import")

    # A dependency must name another entry in this file or a task that already exists.
    for t in tasks:
        if not isinstance(t, dict):
            continue
        label = str(t.get("title") or t.get("key") or "<unnamed>")[:42]
        for dep in t.get("dependsOn") or []:
            if dep not in keys and not UUID_RE.match(str(dep)):
                errors.append(
                    f"[{label}] dependsOn '{dep}' is neither a key in this file nor a task UUID"
                )

    print(f"{args.file}  —  {len(tasks)} entries: {n_new} new, {n_upd} updates, {size_mb:.2f} MB")
    for w in warnings:
        print(f"  WARN  {w}")
    for e in errors:
        print(f"  ERROR {e}")
    if not errors and not warnings:
        print("  OK")

    sys.exit(1 if errors or (args.strict and warnings) else 0)


if __name__ == "__main__":
    main()
