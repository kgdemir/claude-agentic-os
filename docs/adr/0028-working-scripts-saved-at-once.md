# ADR-0028: Working scripts are saved at once

**Date**: 2026-12-26
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

Two rules that load in every session disagreed. `agent-working-rules.md` says to
save a script the first time a command sequence works. `project-tools.md` said
to suggest the script first and wait for a yes. Claude could follow only one of
them, so the same request gave different results in different sessions.

Implemented in commit `b987dab`, on both branches (ADR-0027).

## Decision

- A repeated or multi-step operation that worked is saved under the project's
  `tools/` at once, without asking, and the reply names the new script.
- A change to a script that already exists is still suggested first.

## Alternatives Considered

### Alternative 1: Ask before every new script
- **Pros**: no file appears that nobody asked for.
- **Cons**: one more question for each recipe, and nothing is saved when the question goes unanswered.
- **Why not**: retyping the recipe by hand is the cost that `agent-working-rules.md` records.

### Alternative 2: Save and change scripts without asking
- **Pros**: one rule for both cases.
- **Cons**: a script other people or CI already use could change unnoticed.
- **Why not**: a new file is easy to remove; a changed script can break what calls it.

## Consequences

### Positive
- The two rules agree, and a working recipe is kept the first time.

### Negative
- A project can collect scripts that are used only once.

### Risks
- An unwanted script is committed unseen. The reply names each new script, and commits still happen only when asked.
