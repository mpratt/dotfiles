---
name: prq-tasks-from-commits
description: Turn recent git commits across a folder of repositories into a single PRQ task import file, matched against the tasks that already exist so work gets added to them instead of duplicated. Use this whenever the user wants to generate, import, or sync PRQ tasks from commit history — including phrasings like "create tasks from what I did this week", "what have I committed lately that isn't in PRQ", "generate the import file for the last 15 days", "sync my repos with PRQ", or any mention of prq.guiacereza.tech, tareas, or the task importer alongside git activity. Also use it when the user just asks what work from their repos is missing from the tracker, even if they don't say the word "import".
---

# PRQ tasks from commits

Work gets done in git and needs to end up in PRQ. Doing that by hand means reading a
week of commits, deciding which ones add up to one deliverable, checking whether a task
for it already exists, and hand-writing JSON. This skill does the mechanical parts and
gives you a clear shot at the judgment parts.

The output is **files to review and import**, not API calls. Nothing is written to PRQ
by this skill — the user imports through the UI, which is where project assignment and
final review happen.

## Orientation

Two things are worth holding onto before starting, because they shape every decision below.

**Tasks describe goals, not history.** A commit says what changed; a PRQ task says what
the system needs to do. The existing tasks in the area are all written as requirements
(`Crear Importador de Descuentos por Excel`), never as changelog entries. So even though
the input is completed work, write forward-looking. The person reading the task should
understand the objective without being told it is already finished.

**Grouping is the whole game.** Twenty commits are rarely twenty tasks; they are usually
three or four features plus some housekeeping. Getting that grouping right is more
valuable than any amount of polish on individual fields.

## Inputs

| Input | Default | Notes |
|---|---|---|
| folder | `~/Projects/cereza` | Contains one or more git repos |
| days | 7 | Any range: `--days 15`, `--days 30` |
| area | 1 | PRQ area id for the export |
| token | `$PRQ_TOKEN` | See resolution order below |
| author | none | Offer it if the repos have several committers |

The user states these in whatever words they like — "las últimas dos semanas", "area 2",
"solo mis commits". Read them out of the request; ask only for what is genuinely missing
and cannot be defaulted.

**Resolving the token**, in order, stopping at the first that yields one:

1. `$PRQ_TOKEN` in the environment.
2. A `PRQ_TOKEN=...` line in a `.env` or `.prq-env` file in the folder being scanned, or
   in the directory the command runs from.
3. A token the user gives in conversation.

If none of those produce one, ask — and mention option 1 or 2, since anyone running this
weekly will not want to paste a credential every time.

Never write the token into `prq-tareas.json`, a script, or any file that lands in a repo.
If you read it from a `.env`, check that the file is gitignored and say so if it is not:
a task-tracker token committed to a repo is a real leak, and this workflow puts one right
next to a git remote.

## Workflow

### 1. Collect the commits

```bash
python3 scripts/collect_commits.py <folder> --days <N> --out commits.json
```

Scans every repo in the folder, skips merge commits and lockfiles, and returns
per-commit file stats. Add `--author` to narrow to one person.

**It fetches each repo's remotes first.** A local clone is often behind — work pushed
from another machine, or a branch a colleague pushed, is invisible until fetched — and
under-reporting the week is the worst thing this tool can do. Use `--no-fetch` when
offline or when the repos have no remotes.

Two things in the output deserve attention before you go further:

- If it prints a **WARNING about repos it could not fetch**, those were scanned from a
  possibly stale clone. Say so in the final summary rather than presenting the result as
  complete; the user may want to fix credentials and rerun.
- Commits flagged **`unpushed`** exist only on this machine. That usually means work in
  progress. Still consider them, but weigh them lower when deciding whether something is
  a finished deliverable, and if a task rests entirely on unpushed commits, mention it —
  the user may prefer to wait until it lands.

If it reports zero commits, stop and say so rather than inventing tasks. If some repos
are empty and others aren't, that's normal — just note which.

### 2. Fetch the spec and the existing tasks

Both come from upstream every run. Neither should be cached, assumed, or filled in from
memory of a previous run — the spec defines what the importer accepts today, and the
export is the only thing standing between this and a pile of duplicate tasks.

```bash
curl -fsS https://prq.guiacereza.tech/samples/prq-import-tareas-completo.json -o spec.json
curl -fsS "https://prq.guiacereza.tech/api/tasks/export?token=$PRQ_TOKEN&area=<area>" -o existing.json
```

`-f` makes curl fail on an HTTP error instead of cheerfully writing an error page to the
file, which would otherwise parse as "no existing tasks".

Then confirm the export is real before trusting it:

```bash
python3 -c "
import json; d=json.load(open('existing.json'))
print(d['_export']['count'], 'declared vs', len(d['tasks']), 'present',
      '| area', d['_export']['filters']['area'], '| generated', d['_export']['generatedAt'])"
```

Three ways this goes wrong, all of which look like success:

- **Declared count ≠ tasks present.** The response is truncated or paginated. Stop; a
  partial export means the missing tasks get recreated as duplicates.
- **A stale `generatedAt`.** You are looking at a cached response, not current state.
- **An expired or wrong token**, which typically yields an auth error or an empty list.

An empty or failed export is never a reason to treat everything as new. Say the
comparison could not run and ask how to proceed.

Read the spec each run rather than relying on what you remember of the format — the file
is the authority on which fields exist. `references/formato-prq.md` records how this
particular area uses those fields (real priority names, difficulty conventions, title
voice) and is worth reading alongside it.

### 3. Group the commits into tasks

Read the commit subjects, bodies, and file paths together. Paths are often the clearest
signal: commits touching the same module over several days are usually one feature, even
when the messages look unrelated.

Aim for **one task per deliverable a person would recognise** — a feature, an
integration, a fixed behaviour. Not one per commit, and not one giant task per repo.

- A feature built across five commits over three days is one task.
- A feature spanning a frontend and a backend repo is still **one task**, since it is one
  deliverable. Mention both sides in the description if that's useful.
- Unrelated small fixes are separate tasks, not one "varios arreglos" bucket. That title
  tells a reader nothing and cannot be closed meaningfully.
- Pure housekeeping — dependency bumps, formatting, typo fixes in comments, CI config
  noise — usually should not become tasks at all. Leave it out and say what you dropped
  in the summary. If a dependency upgrade was genuinely substantial (a framework major
  version), that is real work and does deserve a task.

If some commits are ambiguous and could plausibly go either way, group them the way that
produces the more useful task list and flag the call in the summary. Do not stop to ask
about every borderline case; one consolidated question at the end is better than six
interruptions.

### 4. Write each task

Read `references/formato-prq.md` for the house style and full field reference. In short:

**Title** — concise, in Spanish, a requirement or an imperative. Under about 80
characters. No `feat:`, no ticket ids, no past tense.

**Description** — answers *how you get to the goal*: the approach, the concrete systems
and identifiers involved, the edge cases worth knowing. **Omit it entirely when the title
already says everything** — that is common and correct, and many existing tasks have no
description. Never list changed files or commit hashes; that information is in git and
adds nothing to someone picking the task up.

Write only what the commits actually support. Descriptions of this shape invite
plausible-sounding invention — a retry policy implies a fallback, a threshold implies a
default — and a confidently stated edge case that no one implemented is worse than a
short description, because a reader has no way to tell it apart from the real ones. If
the diff does not show it, leave it out. A one-line description is a fine outcome.

**Priority** — `Normal` unless there is a real signal otherwise. `Alta` for hotfixes or
anything the commits show as urgent production work; `Baja` for cosmetic or internal
polish. The area is overwhelmingly `Normal` and that should stay true.

**Difficulty** — integer 1–5, judged as *how hard this was for a senior developer*:

- **3** — the default. Standard feature work: an endpoint, a CRUD screen, a well-understood bug fix.
- **4** — several moving parts, a schema migration, an integration with an external system, a non-obvious design decision, security or performance work.
- **5** — rare. Architecture-level work or a risky migration. Reserving it keeps it meaningful.
- **1–2** — only for genuinely trivial changes, and those usually shouldn't be tasks anyway.

Judge by what the change required, not by line count. A 400-line generated migration can
be a 3; a 30-line fix to a race condition can be a 4.

**Subtasks** — feature-level pieces, not a commit log. Two to five at most, and often
none at all. Each should be something a person could work on and tick off. Descriptions
are capped at 150 characters, so most subtasks are a title alone. If you find yourself
writing one subtask per commit, zoom out.

**dependsOn** — use it when the commits genuinely show ordering (infrastructure before
the feature that sits on it). Reference the other task's `key`. Skip it otherwise;
invented dependencies just block work.

Leave `deadline`, `contributors`, `subscribers`, `comments` and `attachments` alone —
commits don't carry that information, and guessing at subscribers emails real people.

### 5. Match against what already exists

For each candidate task, decide: is this already in `existing.json`?

Compare on **meaning**, not string similarity. `Mejorar el sistema de búsqueda de
artículos` and `Búsqueda de artículos por palabras clave no funciona` are the same work
under different words. Read each existing task's description too — the title is often
the short version.

Occasionally a commit message contains a task UUID or a `/tasks/<uuid>` URL. When it
does, trust it over any semantic judgment and use it directly.

Three outcomes:

- **New** — nothing in the export covers it. Goes in the file with a short descriptive
  `key` of your own (`webhook-stock-proveedores`), or no key at all if nothing depends on it.
- **Exists, and the commits show pieces worth recording** — goes in the same file with
  `key` set to the **existing task's UUID** plus only the new `subtasks`. Because the
  importer applies only the fields present, that adds the subtasks and leaves everything
  else untouched. Do not resend `title` or `description`; that would overwrite what is
  already there, and PRQ has no undo for it.
- **Exists, nothing to add** — leave it out of the file and mention it in the summary so
  the user can see it was considered rather than missed.

Matching is fuzzy and will sometimes be wrong. Two guards:

1. Skew toward **new** when genuinely unsure. A duplicate task is easy to delete; a
   subtask silently grafted onto the wrong task is hard to notice.
2. List every match you made in the summary, with the existing task's title, so the
   user can check your reasoning in one pass.

### 6. Write the file

Write a single `prq-tareas.json`. New tasks and updates live side by side in the same
`tasks` array — the `key` field is what distinguishes them, so no separate files and no
second import:

```json
{
  "tasks": [
    { "key": "webhook-stock-proveedores", "title": "…", "difficulty": 4 },
    { "key": "65d7fae5-fafa-45f5-8d4f-2f5cef2805c1", "subtasks": [ { "title": "…" } ] }
  ]
}
```

The first entry creates, because its key is just a label. The second updates the task
with that UUID, adding subtasks and touching nothing else.

Order the entries new-first, then updates. It makes the file quicker to skim, and the
part that needs the most scrutiny — brand new tasks — is at the top.

If there is genuinely nothing to import, say so plainly rather than writing a file with
an empty array.

Then validate:

```bash
python3 scripts/validate_import.py prq-tareas.json
```

It reports the split (how many new, how many updates) and catches the mechanical
failures: an over-length title, a subtask description past 150 chars, a `dependsOn`
pointing at a key that does not exist, an update entry that would overwrite a title.
Fix anything it reports and re-run before showing the user.

Worth checking the reported split against your own count. If you meant to write two
updates and it says zero, a UUID is malformed and those entries would silently create
duplicate tasks instead of updating.

### 7. Summarise

Keep it scannable. The user is checking your judgment, so lead with the decisions:

- New tasks, by title, with difficulty.
- Updates, showing which existing task each subtask is joining.
- Existing tasks matched with nothing to add.
- Commits deliberately left out, and why — grouped, not listed individually.
- Any grouping or matching call you weren't confident about.
- Anything that made the picture incomplete: repos that couldn't be fetched, tasks
  resting on unpushed commits, an export that looked stale. These belong in the summary
  even when everything else went fine, because the user is the only one who can judge
  whether an incomplete scan is worth rerunning.

Then say where the file is and that it's ready to import. Don't paste the full JSON into
the conversation; it's long and the file is right there.

## Worked example

Input commits, one repo, four days:

```
feat: add discount excel parser
fix: handle empty rows in discount import
feat: outlet format support in parser
feat(webhooks): notify suppliers on stock threshold
chore: bump axios
fix: typo in readme
```

Two features plus housekeeping. The three discount commits are one deliverable, the
webhook commit another; the last two are dropped. Checking the export, a task called
`Crear Importador de Descuentos por Excel` already exists — so that one becomes an
update, while the webhook is new.

```json
{
  "tasks": [
    {
      "key": "webhook-stock-proveedores",
      "title": "Avisar a proveedores cuando el stock baja del mínimo",
      "description": "Cada producto define un stock mínimo. Al cruzarlo, se envía un POST al endpoint configurado del proveedor.",
      "priority": "Normal",
      "difficulty": 4,
      "assignee": "pratt@guiacereza.com",
      "subtasks": [
        { "title": "Configurar el endpoint de aviso por proveedor" }
      ]
    },
    {
      "key": "65d7fae5-fafa-45f5-8d4f-2f5cef2805c1",
      "subtasks": [
        { "title": "Soportar el formato de outlet" },
        { "title": "Omitir filas vacías sin abortar la importación" }
      ]
    }
  ]
}
```

Three things to copy from this. The description states the goal in the present tense and
says nothing about parsers or commits. The subtasks are the feature's real pieces, not
one per commit. And the update entry carries **only** the UUID and the new subtasks —
adding a `title` there would have silently overwritten the existing one.
