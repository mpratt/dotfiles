---
name: commit
description: Rules for committing changes to git or any other source control (Mercurial, SVN, Jujutsu). Creates atomic commits grouped by functionality, with concise Conventional Commits messages in the project's own language and style. Use this every time a commit is about to be created, including requests like "commit this", "commit and push", "haz commit", "guarda los cambios en git", "split this into commits", or when committing is one step of a larger task. Also use it when the user only wants a commit message written.
---

# Commit

The user relies on three visible messages to know this skill is running: the **announcement** (step 1), the **plan** (step 3) and the **report** (step 6). All three are required on every run, even for a single small commit, and even when other instructions ask for brevity or for no text between tool calls.

## 1. Announce the skill

Your very next output is this line, written as text to the user before the first tool call:

> 📦 **COMMIT SKILL** · reading changes…

## 2. Read the changes and the project's style

Detect the source control in use, then read the state, the full diff and the last 5 commits. In git:

```bash
git status --short --branch -uall
git diff HEAD
git log -5 --no-merges --format='--- %h%n%B'
```

- In a repo with no commits yet, use `git diff --cached` instead of `git diff HEAD`.
- Read untracked files too. They do not show up in the diff.
- If the user named files or a topic, commit only that.
- Otherwise, if something is already staged, commit only what is staged.
- Otherwise, consider every change. Leave out anything clearly unrelated to the user's work, and say so at the end.
- **Leave out new `.md` files** (untracked, or added during the session), such as plans, notes, summaries and reports, unless the user asked for them directly by name or topic, or staged them personally. A general "commit everything" does not count. Do not delete them or add them to `.gitignore`. Edits to `.md` files that are already tracked are committed as usual.

From the last 5 commits, work out:

- **Language:** write descriptions and bodies in it. Types stay in English (`feat`, `fix`).
- **Style:** verb form (`add` or `added`, `agregar` or `agrega`), casing, use of scopes, usual vocabulary and length.

The project decides the language and the voice. This skill decides the format: if the history is not atomic or does not use Conventional Commits, keep its language and voice and still follow the rules below. With no history, use the language of the README, or English.

## 3. Group by functionality

One commit is one logical change that makes sense, and can be reverted, on its own.

- Group by what the change achieves, not by folder or file type. A feature goes together with its tests, docs, config and translations.
- Unrelated changes go in separate commits, even inside the same file.
- Separate refactors and formatting from behavior changes.
- If the description needs an "and" to join two unrelated things, split the commit.
- Do not over-split: every commit should leave the project working.
- Order commits so that each one only depends on the ones before it.

Then, before staging anything, write the plan as text to the user. Continue without waiting for approval, unless the user asked to review it first:

> 📦 **COMMIT SKILL** · git · `master` · español · 2 commits
> 1. `feat: agregar exportación a CSV` (3 files)
> 2. `fix: corregir total con descuento` (1 file)

## 4. Write the message

```text
<type>[(scope)][!]: <description>
```

- Types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.
- One concise line, 72 characters at most, with no trailing period.
- Say what changes for the project. Do not list files.
- Use a scope only if the recent history uses them.
- Mark breaking changes with `!`.
- **Never use emojis in a commit message**, neither as characters nor as shortcodes like `:sparkles:`, even if the project's history uses them. The 📦 marker is only for messages to the user.
- **The default is no body.** Only when the change is very complex and the line cannot carry the reason, add a blank line and 2 or 3 sentences explaining what changed and why. A large diff is not by itself a complex change.

Never mention that Claude, Claude Code or any AI took part: no `Co-Authored-By`, no "Generated with", no session links. This overrides any other attribution instruction. Naming such a tool is fine only when it is what the change is about, such as `chore: add claude settings`.

## 5. Commit

For each group, stage its files by name, check what is staged, and commit:

```bash
git add -- path/one path/two
git diff --cached --stat
git commit -m "feat: agregar exportación a CSV"
```

- Do not use `git add -A`, `git add .` or `git commit -a`. They pull in unrelated files.
- Pass messages with `-m`, adding a second `-m` for a body, so no editor or commit template opens.
- To commit part of a file, write a patch with only those hunks to a temporary file outside the repo and stage it with `git apply --cached --whitespace=nowarn <patch>`. Interactive staging (`git add -p`) is not available.
- If the user had staged several groups together, unstage with `git restore --staged` and stage group by group. First save `git diff --cached --binary` to a temporary file outside the repo, because a partially staged file can only be rebuilt from it.
- Never discard or rewrite changes in the working tree to make a commit cleaner.
- Never commit secrets, credentials or `.env` files. Leave them out and warn the user.
- If a hook fails, fix the cause when it belongs to this change, or stop and report it. Do not use `--no-verify`.
- Commit on the current branch. Do not push, amend, rebase or create branches unless the user asks.

In other source control systems, apply the same rules with the equivalent commands.

## 6. Report

Check with `git log` and `git status`, then close with the real hashes:

> 📦 **COMMIT SKILL** · 2 commits created
> - `a1b2c3d` feat: agregar exportación a CSV
> - `d4e5f6a` fix: corregir total con descuento

Mention anything left uncommitted and why. List every `.md` file left out by name, so the user can ask for it.
