# ADR-0027: One branch per model generation

**Date**: 2026-12-26
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

The pack is mostly prompt text, and prompt text ages with the models. Wording
written to push an older model, such as rules in capitals, is followed too
literally by a newer one. The pack had one branch, so a rule reworded for the
newest models would change under people still running older ones.

Commit `b987dab` lands the fixes both sides need and makes CI run on the second
branch.

## Decision

- `main` is for the newest model of each family: Opus 5.6, Sonnet 5.6,
  Fable 5.2, Haiku 5.5, and later ones.
- `5.5-and-older` is a copy of `main` made right after this ADR. It is for
  Opus 5.5, Sonnet 5.5 and earlier models.
- New features and wording for new models go to `main` only.
- `5.5-and-older` gets bug and security fixes only. They are committed on `main`
  first, then copied with `git cherry-pick -x`. `main` is never merged into it.
- CI runs on pushes to both branches.

## Alternatives Considered

### Alternative 1: One branch with wording that suits every model
- **Pros**: one place to edit, no copying of fixes.
- **Cons**: every rule stays a compromise, and each change needs a check on old and new models.
- **Why not**: the wording older models need is what gets in the way of newer ones.

### Alternative 2: A model option in `install.sh`
- **Pros**: one branch; the installer picks the wording.
- **Cons**: two versions of each reworded rule side by side, and more placeholders (ADR-0001).
- **Why not**: more installer code and tests for text that is meant to stop changing.

### Alternative 3: A tag on the last commit for older models
- **Pros**: nothing to maintain.
- **Cons**: a tag cannot take a fix.
- **Why not**: the older version still needs bug and security fixes.

## Consequences

### Positive
- `main` can be reworded for new models without changing anything for older ones.
- Older models keep a tested version that still gets fixes.

### Negative
- A fix that both branches need is committed twice.
- `~/.claude` holds one copy of the pack for every model, so a machine that uses both old and new models has to pick one branch.
- `runclaude` pulls only `main`, so a checkout on `5.5-and-older` needs `git pull` by hand.

### Risks
- The branch name suggests that Fable 5.2 and Haiku 5.5 belong on it. The README of each branch has to name its models.
- The branches drift apart, and a cherry-pick stops applying cleanly. The fix is then written by hand on the older branch.

## Amendment 2026-12-26

The split is in place: `b5f866b` on `5.5-and-older` and `73b3390` on `main` name
the models of each branch, and `97eab33` puts the rules in capitals into plain
wording on `main` only.

## Amendment 2026-12-27

`main` now adapts to older models by itself (ADR-0031), so a machine that uses both
no longer has to pick a branch. `5.5-and-older` stays for people who want the full
older rule set, with the same policy: bug and security fixes only.
