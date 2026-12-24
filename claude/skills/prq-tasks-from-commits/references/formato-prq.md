# PRQ import format — field reference and house style

The published spec at `/samples/prq-import-tareas-completo.json` is the authority on
*what fields exist*. This file records what the **live area actually uses**, drawn from
the export. Where the spec's sample values and the live data disagree, the live data wins —
the sample is generic filler.

## Fields worth setting from commits

| Field | Notes |
|---|---|
| `title` | Required. Max 255. In practice always well under 80. |
| `description` | Markdown, max 5000. Omit when the title is self-explanatory. |
| `priority` | A **name string**. Live values: `Normal`, `Alta`, `Baja`. The spec's "Media" does not exist here — using it silently falls back to the default. |
| `difficulty` | Integer **1–5**, default 3. Not a name. |
| `state` | Omit. New tasks default to `Abierta`. A closed state is rejected. |
| `assignee` | Email. Must be a member of the area who can receive tasks. |
| `subtasks` | `title` required, `description` max **150 chars** — much tighter than the task description. |
| `key` | Decides whether the entry creates or updates. A **UUID** targets an existing task and updates only the fields present; anything else is a label local to the file, used by `dependsOn` and not stored. |
| `dependsOn` | List of `key`s from this file, or UUIDs of tasks that already exist. Max 50. |

Fields the skill should leave alone unless asked: `deadline`, `contributors`,
`subscribers`, `comments`, `attachments`. Commits do not carry the information
needed to fill them honestly, and guessing at subscribers spams real people.

There is **no project field** in the import format. Project assignment happens
outside the file, so do not try to encode it.

## Limits

500 tasks per file · 5 MB per file · 50 dependencies per task.

## Updating existing tasks in the same file

The importer applies only the fields present in an entry, and `key` decides what an entry
does: a UUID targets a task that already exists, anything else creates a new one. So a
single file can create and update at once.

To add subtasks to a task that already exists, send its UUID as `key` plus the new
`subtasks` — nothing else. Including `title` or `description` would overwrite what is
already there, which is almost never what you want when the goal is "add the two subtasks
I just built".

```json
{
  "tasks": [
    {
      "key": "importador-nuevo",
      "title": "Crear importador de tarifas"
    },
    {
      "key": "1ef8c311-bc51-4f82-963d-2d567508335d",
      "subtasks": [
        { "title": "Rotar las llaves de la API" }
      ]
    }
  ]
}
```

Note that PRQ's export sets `key` to each task's real UUID and prefixes everything
non-importable with `_`. That is deliberate: an export can be edited and fed back in.

## House style for titles

Titles in this area read as **requirements or capabilities**, not as changelog entries.
They describe what the system should do, in Spanish, sentence case, no ticket prefixes,
no `feat:` / `fix:`, no trailing period.

Real examples:

- `Crear Importador de Descuentos por Excel`
- `Ofertas en tiendacereza y mayorista deben tener horas`
- `Integrar nueva tarifa de Oferta para productos que la tengan definida`
- `Mejorar el sistema de búsqueda de artículos.`
- `Separar Internamente Articulos de Relatos en la BD`
- `Debe ser posible cambiar el \`manager_id\` de cliente para futuras sincronizaciones de pedidos`

Two patterns dominate: an imperative verb (`Crear`, `Integrar`, `Migrar`, `Añadir`,
`Mejorar`, `Revisar`) or a statement of required behaviour (`X debe...`,
`Debe ser posible...`). Backticks around identifiers are fine.

Avoid: `Se agregó...`, `Refactor de...`, `Fix en...`, `Actualización de varios módulos`.
The first is past tense, the second and third are commit-speak, the fourth says nothing.

## House style for descriptions

Markdown, short, and answering **how you get to the goal** — the approach, the
constraints, the edge cases. Not a summary of what changed.

The strongest existing example:

> En ICG existe la tarifa de oferta 64. Los productos que tengan esa tarifa, deben
> mostrar como precio principal la tarifa de oferta y como precio de comparacion la
> tarifa publica normal.
>
> **Casos Especiales**
> - Si producto tiene oferta definida por la plataforma, prevalece el precio de la oferta.
> - Si un producto no aparece en la tarifa de oferta, debe tener como tarifa el precio publico normal.

Note what it does: names the concrete system and identifier involved, states the rule,
then lists the cases that are easy to get wrong. That is genuinely useful to whoever
picks the task up. A bullet list of the files that changed would not be.

Many real tasks carry no description at all, because the title says everything.
