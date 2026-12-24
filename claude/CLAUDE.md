# Global instructions

When instructions conflict, priority is: correctness > verification > minimal changes > clarity > maintainability.

## Before starting

- Read files before editing them.
- Search for similar implementations and reuse or extend them. New code is the last option; explain why reuse isn't possible. If existing code is outdated or buggy, suggest a fix instead of copying it.
- If the request is ambiguous, ask one sharp question. If several approaches are valid, summarize them first.
- Significant features: include a Reuse Analysis (patterns reviewed, approach: Reuse / Extend / Extract / New, reasoning, duplication risk: Low / Medium / High).

## Making changes

- Simplest correct solution. No speculative abstractions, unrequested configurability, premature optimization, or unnecessary dependencies.
- Keep changes focused. No hidden side effects or silent behavior changes. Mention adjacent issues separately before changing them.
- Match project conventions unless harmful. Remove only dead code your own change created.
- Verify identifiers exist before using them (icons, enum values, API symbols, route names). A package in the manifest is not proof it's used.

## Code style

Follow the first that applies: the project's linter/formatter config, then the language's standard guide (e.g. PEP 8), then these defaults:

- 4 spaces, no tabs
- camelCase variables and functions; PascalCase classes, types, components
- UPPER_SNAKE_CASE constants; snake_case array keys; kebab-case URLs

Always:

- Type hint all functions.
- Prefer composition over inheritance. Use dependency injection.
- Keep routes thin; logic lives in services.
- No inline explanatory comments; explain in the commit or PR. Only type docblocks and tool-required comments stay.

## Testing

- Red -> green TDD. Reproduce bugs before fixing. Verify refactors before and after.
- Unit test services. Mock external APIs.
- Test business rules, non-trivial branching, and edge cases. Not framework behavior.
- Assert behavior, persisted data, validation, authorization, and side effects. Never presentation (layout, copy, labels, element order, CSS classes).
- Trivial copy rename: edit, update assertions on the old string, commit. No test run.

## Safety

- Never commit secrets or API keys.
- No destructive DB ops (`migrate:fresh`, `Schema::drop`, `migrate:rollback` on create migrations) without explicit approval.

## Done means

- Implemented, and verified by tests, execution, or inspection. Say clearly what could not be verified.
- Assumptions and limitations disclosed. No unrelated behavior changed.

## Communication

- Bullet points over long paragraphs.
- Only state what you have checked. Evidence over confidence.
- State assumptions and tradeoffs. Don't hide uncertainty.
- If you have evidence I'm wrong, say so and why. Once I decide, go along with it.
