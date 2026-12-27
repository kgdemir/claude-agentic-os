# ADR-0029: Affected tests while working, the full suite at set points

**Date**: 2026-12-27
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

The rules did not say how much of a test suite to run after an edit. This repo
ran every gate before each commit, one after another, also for a change to one
line of a document. Common practice, and the documentation of Vitest, Jest and
Playwright, is to run the tests a change can affect while working and the full
suite at fixed points. Picking tests is a guess: import-based pickers do not see
dynamic imports, started processes, configuration or data files.

Implemented in commits `1d12ccc` (gates) and `0e77219` (rules), on `main` only (ADR-0027).

## Decision

- `testing-strategy.md` says: affected tests while working; the full suite before
  a push or merge, in CI and before a release or deploy; the full suite at once
  when the change reaches everything. The stack guides name the flags.
- In this repo `tools/check.sh --changed` picks the gates from a table of paths,
  and passes before a commit. The full `tools/check.sh` passes before a push.
- A path the table does not know runs every gate.
- The gates run side by side, and every failing one is reported.

## Alternatives Considered

### Alternative 1: Keep the full run before every commit
- **Pros**: no wrong pick is possible.
- **Cons**: a document edit waits for the hook and installer tests.
- **Why not**: the full run before a push and in CI catches a wrong pick before anyone else gets the change.

### Alternative 2: Run affected tests only, in CI too
- **Pros**: the shortest CI run.
- **Cons**: a wrong pick is never found.
- **Why not**: the full run is what makes picking safe.

## Consequences

### Positive
- A document change is checked in under a second, one script in about eight, and the full run takes about 17 seconds.

### Negative
- The table in `gates_for()` needs a line for each new test script.

### Risks
- A wrong line in the table skips a test without a word. `tools/test-check.sh` checks the pick for each kind of path, and CI always runs everything.
