# ADR-0025: A prompt hook offers off plugins and points to on ones

**Date**: 2026-12-11
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

ADR-0024 leaves eight plugins installed but off. Their skills, agents and
commands are then missing from Claude's lists, so a prompt such as
`/prompt-optimizer`, "review using ecc" or "review using all tools" is answered
without them, and nothing says why. The `CLAUDE.md` line that names the off
plugins helps only when Claude connects a skill name to its plugin, which it
cannot do for a skill it has never seen listed. A test with `claude -p` showed
that a slash command Claude Code does not know still reaches a
`UserPromptSubmit` hook as the raw prompt.

The same ADR moves plugins to project scope (`.claude/settings.local.json`),
but `check-lsp-servers.py` read only `~/.claude/settings.json`, so an LSP
plugin turned on for one project was never checked. And the language-server
setup rules moved from a core guide to `guides/tools/lsp-servers.md`, which
loads only when Claude reads it.

Implemented in commit `dbe3e72`.

## Decision

A new `UserPromptSubmit` hook, `check-plugin-mention.py`, never blocks. On each
prompt it lists every installed plugin's skill, command and agent names (a few
milliseconds) and reads which plugins are on for this project. It counts a
name only in a form that is clearly a request: `/name`, `plugin:name`, an off
plugin's own name as a word, or an item name with a hyphen as a word. Then:

- an off plugin named: Claude asks in one `AskUserQuestion` whether to turn it
  on for this project (`--scope local`), everywhere, or not at all; after the
  command, the user types `/reload-plugins`, which loads it mid-session;
- an on item named without a slash: Claude is told to use it;
- "all tools" after a word that asks to use them ("review using all tools",
  "use every skill"): Claude uses every on
  tool `guides/tools/skills.md` lists for the task, which overrides "one
  reviewer per diff", and offers the off plugins that fit.

A name the user or project has as its own skill, command or agent, or that is
one of Claude Code's own commands (`BUILT_IN_COMMANDS`), is not counted.
Neither is text inside `<task-notification>`: a subagent's result arrives as
a prompt, and its words are not the user's. A `/plugin:item` that is on
already runs, so it gets no note. An error in the hook is logged to stderr
and the prompt goes on.

`check-lsp-servers.py` gains `enabled_plugins()`, which merges the user's
settings with the project's `.claude/settings.json` and
`.claude/settings.local.json` (a later scope wins). `check-plugin-mention.py` and `check-symbol-search.py`
(ADR-0016) use it with the project root (`CLAUDE_PROJECT_DIR`), not the
folder a command runs in. When it
warns about a missing server, its message carries the text of
`guides/tools/lsp-servers.md`, so those rules are loaded without a Read.

## Alternatives Considered

### Alternative 1: A prompt-type hook (a model decides)
- **Pros**: understands any wording, not only the listed forms.
- **Cons**: a model call on every prompt: seconds of delay and usage each time.
- **Why not**: the names are known; a lookup does the same in milliseconds.

### Alternative 2: Turn the plugin on from the hook
- **Pros**: no question; the plugin is ready after a reload.
- **Cons**: changes settings without a yes, and the plugin still needs
  `/reload-plugins`, which only the user can type.
- **Why not**: the owner asked for a question first.

### Alternative 3: Match every item name as a word
- **Pros**: catches "use the plan skill".
- **Cons**: one-word names (`plan`, `learn`, `pr`) appear in ordinary prompts
  and would raise an offer on most of them.
- **Why not**: a hyphen, slash or plugin prefix shows intent; plain words do not.

## Consequences

### Positive
- An off plugin is one question away when it is asked for, so the 48K tokens
  ADR-0024 saves do not cost the tools.
- An LSP plugin turned on per project is checked, and the setup rules arrive
  with the warning.

### Negative
- `BUILT_IN_COMMANDS` is a hand-kept list; a new built-in that an off plugin
  also names raises an offer until it is added.
- An off item named in a one-word form is missed, and "all tools" without one
  of the listed use words ("review by all agents") is too.

### Risks
- The unknown-slash-command test used `claude -p`; an interactive session may
  reject an unknown command before the hook runs. Then the plugin-name and
  hyphenated forms still work.
