# claude-agentic-os — portable Claude Code rules pack

Global rules, guides and templates for Claude Code, plus `install.sh`, which fills in
per-person placeholders and installs them into `~/.claude`.

## Stack & Architecture
- `.claude/` is the **product**, not this repo's own config: `.claude/CLAUDE.md` is the
  template installed as `~/.claude/CLAUDE.md`, with `{{PLACEHOLDERS}}` left unfilled on
  purpose. Never fill them in here.
  Claude Code still loads that template as project instructions in this repo: where it
  shows a placeholder, follow the filled-in copy in `~/.claude/CLAUDE.md`.
- `.claude/guides/core/` is `@`-imported into every session; `stacks/`, `tools/`,
  `features/`, `plugins/` and `addons/` are add-ons listed with a trigger and read
  on demand (ADR-0007). One topic per file; a tool or feature never hides inside
  a stack or core guide. `.claude/templates/*.md`,
  `.claude/hooks/check-agent-brief.py` (ADR-0006),
  `.claude/hooks/check-bash-command.py` (ADR-0009, ADR-0023),
  `.claude/hooks/log-usage.py` (ADR-0012),
  `.claude/hooks/check-lsp-servers.py` (ADR-0013),
  `.claude/hooks/check-plugin-mention.py` (ADR-0025),
  `.claude/hooks/follow-model.py` (ADR-0031),
  `.claude/hooks/check-symbol-search.py` (ADR-0016), `.claude/bin/runclaude`,
  `.claude/bin/lsp-setup` (ADR-0018), `.claude/bin/ask-llm`,
  `.claude/bin/ask-llm-web` (ADR-0019, ADR-0020), `.claude/bin/ollama-pick` (ADR-0021),
  `.claude/statusline.sh`.
- `install.sh` — Bash; detection, substitution, plugins, statusline, settings merge,
  hook registration, auth. Inline Python for JSON edits.

## Commands
- `tools/check.sh` — every gate below plus a trial install, side by side; CI runs it too.
  `--changed` runs only the gates the uncommitted changes can affect; `--list` names them.
- `tools/test-check.sh` — which gates `--changed` picks for each kind of path.
- `tools/test-install.sh` — `install.sh -y` in throwaway homes, on Linux and as
  Git Bash with stub `uname`, `cygpath` and `python3` (ADR-0026).
- `tools/test-hooks.sh` — sample events through all seven hooks, plus the
  usage reports (ADR-0009, ADR-0012, ADR-0016, ADR-0025).
- `tools/test-lsp-setup.sh` — `lsp-setup` against throwaway projects with stub
  `claude`, `npm` and `rustup` (ADR-0018).
- `tools/test-ask-llm.sh` — `ask-llm` against a stub `llm`, and `ask-llm-web`'s
  answer wait against a fake page (ADR-0019).
- `tools/test-ollama-pick.sh` — `ollama-pick` against fake ollama.com pages and
  stub `nvidia-smi` and `ollama` (ADR-0021).
- `tools/check-guides.sh` — guide structure: reason lines (baseline
  `tools/check-guides.baseline`), paths, trigger rows, YAML, leak names from the
  gitignored `tools/leak-names.local`.
- `tools/sync-live.sh [--dry-run]` — copy changed pack files into the live
  `~/.claude`, answers from the gitignored `tools/sync-live.local` (ADR-0010).
- `tools/check-values.sh` — fails when `README.md` or the guide quote a settings value
  that differs from `install.sh`, a download limit that differs from the hook,
  or another off-plugin list (ADR-0005, ADR-0023, ADR-0024).
- `tools/cleanup-cache.sh [--apply]` — owner's machine housekeeping (pip/uv,
  dotnet bin/obj, NuGet, npm caches; snap/apt with sudo). Not part of the pack;
  `~/cleanup-cache.sh` symlinks here, run by `cleanup-cache.timer` and cron.
- `bash -n install.sh` — syntax check.
- `python3 -m py_compile .claude/hooks/*.py` — hook syntax check (remove the
  `__pycache__` it leaves; `tools/check.sh` does not leave one).

## Quality gates
- `tools/check.sh --changed` passes before a commit, the full `tools/check.sh` before a push; with `tools/leak-names.local` present locally, so the
  leak check runs (CI skips it).
- A new test script or kind of file gets its line in `gates_for()` in `tools/check.sh`.
- Every warn or log case added to a hook gets a silent twin in `tools/test-hooks.sh`.
- Installer changes stay idempotent and never overwrite the person's settings (ADR-0002).
- A new placeholder needs a matching `sed` expression in `install_file()` (ADR-0001).
- No magic numbers/strings — values shared with docs live once in `install.sh`,
  or in the hook that uses them (ADR-0005).

## Conventions
- Rules are project-agnostic and carry their cost, or a `*Why:*` line when preventive (`CONTRIBUTING.md`, ADR-0008).
- Branches (ADR-0027): `main` is for the newest model of each family; `5.5-and-older` gets
  bug and security fixes only, by `git cherry-pick -x` from `main`. On `main`, wording only older
  models need goes in `guides/models/5.5-and-older.md`, under 10,000 characters with caveman's rules. Never merge `main` into it.
- Git: stage named paths only — never `git add -A`/`.`.
- Owner: Kerim Gökhan DEMİR. Never add AI attribution to any file, commit, or PR.

## Architectural decisions
- ADRs in `docs/adr/`, template `~/.claude/templates/adr-template.md`, index
  `docs/adr/README.md`. Significant decision: add an ADR right after the commit that
  lands it, citing that commit's SHA.

## Docs
- This repo keeps `README.md`, `CONTRIBUTING.md`, `SECURITY.md` and `docs/adr/` only.
  No `capabilities.md`, `docs/user-guides/` or PDF: the pack has no end users or UI.
- Docs change only on request; after a code change, name the doc that needs a line and stop.

## Session continuity & memory
- **Memory index:** `~/.claude/projects/-home-kgdemir-claude-claude-agentic-os/memory/MEMORY.md`.
