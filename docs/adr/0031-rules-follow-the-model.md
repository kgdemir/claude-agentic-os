# ADR-0031: Rules and caveman level follow the session's model

**Date**: 2026-12-27
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

`main` is written for the newest models (ADR-0027), but `/model` can move any
session to an older one. The installer also set caveman to `ultra` for every
model, and Anthropic's guidance says Opus 5.6 follows such styles literally and
becomes hard to read. `~/.claude` is shared by all open sessions, so its files
cannot be swapped for one session without changing the others.

Implemented in commit `8720e2b`, on `main` only.

## Decision

- `hooks/follow-model.py` runs on `SessionStart` and `PostModelSwitch`. Models
  older than Opus 5.6, Sonnet 5.6, Fable 5.2 or Haiku 5.5 count as older.
- On an older model it sends `guides/models/5.5-and-older.md` as context and turns
  caveman on at `ultra`. Back on a newer one it turns caveman off and says that
  the older rules no longer apply.
- The installer sets `CAVEMAN_DEFAULT_MODE=off`, so a failed hook leaves the
  setting for the newest models.
- A caveman level picked by hand stands until the session moves between an older
  and a newer model.
- The hook remembers the model per Claude Code process, because `SessionStart`
  does not name it after `/clear`.

## Alternatives Considered

### Alternative 1: Swap the rule files when the model changes
- **Pros**: older models get exactly the files of `5.5-and-older`.
- **Cons**: two open sessions on different models overwrite each other's rules, and a switch during a session does not reload them.
- **Why not**: the two sets differ by about 100 lines, which fit in one message.

### Alternative 2: Switch the caveman level only
- **Pros**: no second rules file to maintain.
- **Cons**: older models lose the firmer wording that `main` dropped.
- **Why not**: the owner chose both.

## Consequences

### Positive
- One install serves old and new models, also when the model changes during a session.

### Negative
- `5.5-and-older.md` is a short form of the older rules, not all of them. The branch keeps the full set.
- The version table in the hook needs an edit when `main` moves to newer models.

### Risks
- `claude -p` does not name its model at the start, so an older model there gets the rules for newer ones.
- The hook calls caveman's own start script. If the plugin moves or renames it, the level stays at `off`.
- `PostModelSwitch` needs Claude Code 2.1.251 or later.
