# ADR-0024: Rarely used plugins are installed but left off

**Date**: 2026-12-11
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

ADR-0003 installs and enables every plugin in the set. An enabled plugin puts
the names and descriptions of its skills, agents and MCP tools into every
session, used or not. `claude plugin details` measured the always-on cost on
the owner's machine at about 55K tokens per session, 45K of it from ECC alone,
before the session did any work. The usage logs (ADR-0012) for a month showed 2
of ECC's 378 skills and 4 of its 68 agents used, and `drywall`,
`frontend-design`, `commit-commands`, `claude-code-setup`,
`claude-md-management`, `plugin-dev` and `skill-creator` not used at all.
Dropping them was ruled out: the owner wants them at hand when a task calls
for one.

Implemented in commit `3c6f45f`.

## Decision

`PLUGINS_OFF` in `install.sh` names eight plugins: `ecc`, `drywall`,
`frontend-design`, `commit-commands`, `claude-code-setup`,
`claude-md-management`, `plugin-dev`, `skill-creator`. They are installed and
auto-updated like the rest, but written as `false` in `enabledPlugins`. A
plugin that already has an on/off setting keeps it: the installer reads
`enabledPlugins` before `claude plugin install` runs and writes those values
back (ADR-0002).

The installed `CLAUDE.md` has a short "Plugins off by default" section that
lists them. When a task needs one, or the person asks, Claude offers
`claude plugin enable <id> --scope local`, which turns it on for that project
only (`.claude/settings.local.json`), and the person types `/reload-plugins`
or starts a new session. `guides/tools/skills.md` says which of its tools
start off. `tools/check-values.sh` fails when the list in `CLAUDE.md` or the
README differs from `PLUGINS_OFF`.

## Alternatives Considered

### Alternative 1: Uninstall them
- **Pros**: nothing downloaded, nothing auto-updated, no third-party code on disk.
- **Cons**: turning one on means a marketplace add and an install mid-session,
  a download that may hit the hotspot rule (ADR-0023).
- **Why not**: the owner wants them one command away.

### Alternative 2: Keep them on, trim per project
- **Pros**: no change for people who use ECC daily.
- **Cons**: every project that does not need them pays 48K tokens until someone
  turns them off; a person who never reads the cost never does.
- **Why not**: the default should be the cheap state; turning on is one command.

### Alternative 3: Turn on at user scope when asked
- **Pros**: asked once, on everywhere.
- **Cons**: the cost returns to every project, including those that never need
  the plugin.
- **Why not**: project scope matches the need; the person can still choose user
  scope by hand.

## Consequences

### Positive
- About 48K fewer tokens of context in every session that does not need them.
- ECC's hooks and MCP servers stop running where nobody asked for them.

### Negative
- A task that needs an off plugin takes one extra question and a reload.
- `guides/tools/skills.md` names tools that may not be loaded.

### Risks
- `/reload-plugins` picking up a plugin enabled mid-session was not tested;
  a new session is the fallback.
- Existing installs keep their current `true` settings; the owner's machine was
  switched by hand.

## Amendment 2026-12-11

`/reload-plugins` does load a plugin turned on mid-session: `plugin-dev`,
enabled with `--scope local`, showed its agents and skills after it. The
`check-plugin-mention.py` hook now offers an off plugin when a prompt names it
(ADR-0025).
