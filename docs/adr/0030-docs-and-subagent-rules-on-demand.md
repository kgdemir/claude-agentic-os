# ADR-0030: Docs and subagent rules load on demand

**Date**: 2026-12-27
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

The core guides, imported into every session (ADR-0007), had grown to about
6,000 words together with `CLAUDE.md`. Anthropic's guidance for Claude Code is
that every loaded line takes attention on every task, and that rules for one
kind of work should load only for that work. The three docs guides and most of
the subagent rules matter only when a task writes docs or starts an agent.

Implemented in commit `b24eaf7`, on `main` only (ADR-0027).

## Decision

- `project-docs.md`, `docs-updates.md` and `docs-folder.md` move from `core/` to
  `features/`, each with a trigger row.
- The rules for briefing, waiting on and limiting subagents move from
  `agent-working-rules.md` §3 to `tools/subagents.md`.
- Core keeps the short form: update docs only when asked, write an ADR after the
  commit, one reviewer per diff, and a pointer to `subagents.md`.
- `install.sh` moves old copies of the docs guides in `core/` aside as backups.

## Alternatives Considered

### Alternative 1: Keep every rule always loaded
- **Pros**: no trigger can be missed.
- **Cons**: every session pays for rules most sessions do not use.
- **Why not**: a longer set of rules is followed less well.

### Alternative 2: Move the docs guides only
- **Pros**: the subagent rules cannot be missed.
- **Cons**: about 400 words stay loaded for sessions that start no agent.
- **Why not**: the `check-agent-brief.py` hook still reminds of the brief and the limits when an agent starts.

## Consequences

### Positive
- About 4,600 words load instead of about 6,000.

### Negative
- One more file to read before a docs or subagent task.

### Risks
- A trigger is missed and a guide is not read. The core pointers and the hook cover the rules that cost most when missed.
