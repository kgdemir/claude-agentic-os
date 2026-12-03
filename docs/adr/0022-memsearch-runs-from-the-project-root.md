# ADR-0022: memsearch runs from the project root; strays are warned about and listed, never deleted

**Date**: 2026-12-04
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

Each project has one memsearch database (ADR-0004). The global
`~/.memsearch/config.toml` that `runclaude` writes sets `milvus.uri` to the
relative path `.memsearch/milvus.db`, and memsearch resolves it against the folder
it runs in. The plugin's own hooks run it from the project root, but a recall
or search run by hand from a subfolder opens, or creates, a second index there.
In one project, eight such stray indexes (about 78M) built up beside the real
one, each holding a stale collection.

A project-level `.memsearch.toml` cannot set the uri, and an `env:VAR` value in
the config fails when the variable is unset.

Implemented in commits `004cef5` (hook and guide line) and `a15d196` (launcher).

## Decision

- `guides/plugins/memsearch.md` says to run `memsearch` from the project root, or
  pass `--milvus-uri <root>/.memsearch/milvus.db`.
- `check-bash-command.py` (ADR-0009) warns when a `memsearch` call that opens the
  index runs below the project root and the root already has an index. It finds
  the root the way the plugin does: `CLAUDE_PROJECT_DIR`, else the folder the
  command runs in, then that folder's git top level. It follows `cd`, undoes a
  `cd` made inside a `( … )` subshell, and sees through `uv run`, `uvx`,
  `timeout`, `nice` and `nohup`. It stays silent for subcommands that never open
  the index (`config`, `skills`, `summarize`, `transcript`), for `--help`, for an
  absolute, `~` or server `--milvus-uri`, and when the root is the home folder.
- `runclaude` lists every `.memsearch/` below the project root other than the
  real one, with an `rm -rf` command to remove them, and never deletes anything.
  A folder that holds `memory/` notes (a nested repository or worktree, perhaps)
  is listed apart and left out of that command. The list prints again just
  before Claude starts, since the setup output scrolls it away.
- On a new session, `runclaude` also tells Claude through
  `--append-system-prompt`: a count, the real index path and a `find` command to
  list the strays, never the paths found. Folder names come from the
  repository, and system prompt text is read as instructions. A resumed session
  keeps its first system prompt, so it gets only the terminal notice.

## Alternatives Considered

### Alternative 1: An absolute uri from an environment variable
- **Pros**: every run opens the root index, whatever folder it starts in.
- **Cons**: memsearch fails when the variable is unset, so a run from any other
  shell, tool or machine breaks; the global config would depend on per-session
  state.
- **Why not**: it trades a stray folder for a hard failure.

### Alternative 2: An absolute uri in the global config
- **Pros**: no warning or scan needed.
- **Cons**: the global config is shared by every project, so one fixed path puts
  them all in one database.
- **Why not**: it breaks ADR-0004.

### Alternative 3: `runclaude` deletes the strays itself
- **Pros**: no manual step.
- **Cons**: a `.memsearch/` below the root can belong to a nested repository or
  worktree and hold notes; a launcher that deletes folders without a look is
  hard to trust.
- **Why not**: the person checks before anything is removed.

### Alternative 4: The found paths in Claude's system prompt
- **Pros**: Claude can offer the exact remove command at once.
- **Cons**: a crafted folder name in a cloned repository would put its text into
  the system prompt.
- **Why not**: Claude runs the `find` itself and reads its output as data.

## Consequences

### Positive
- A stray index is flagged when the command that would make it runs, and any
  left over are listed at the next launch.
- Notes in a nested `.memsearch/memory/` are never offered for removal.

### Negative
- The scan walks the project tree on every launch, pruning the usual build and
  dependency folders.
- A resumed session hears about strays only in the terminal.

### Risks
- A memsearch release that changes how the uri resolves, or adds subcommands,
  can make the hook warn wrongly or stay silent; each case has a twin in
  `tools/test-hooks.sh`.
