# <project-name> — <one-line product type>

<One sentence: what the app does, main features.>

## Stack & Architecture
- **Backend:** <runtime + version, architecture style> — <project/folder> (<responsibility>)
  → <next layer> (<responsibility>) → ... Solution: `<solution file>`.
- **Frontend:** <framework + build tool + language> in `<folder>`. State via <approach, key file>.
- **<Other component, e.g. media/worker/realtime>:** `<folder>` — <responsibility, transport>.
- <Anything out of scope unless explicitly requested.>
<One line per part. Leave out what the code shows at a glance: file lists, folder trees, conventions a linter enforces.>

## Commands
Run through `tools/` scripts (see global rules); raw commands listed for reference.
- `tools/<script>.sh` — <what it does>
- ...

<Per-part raw commands: dev, build, lint, test, run, and how to run one test file.>
<Platform limits, e.g. projects that do not build on some OS and the workaround.>
<One-time per-clone setup, e.g. git hooks install, and why it is needed.>

## Quality gates
- <One bullet per stack, with the exact gate its stack guide names (e.g. .NET: warnings as
  errors + test gate, `~/.claude/guides/stacks/dotnet.md`; TypeScript: `tsc --noEmit`,
  `~/.claude/guides/stacks/typescript.md`; ESLint: `--max-warnings=0`,
  `~/.claude/guides/tools/eslint.md`). Drop stacks the project does not use.>
- <Project-specific gates: contract checks, evals, type-check, etc.>
- <Tests: `tools/test.sh --changed` while working, `tools/test.sh` (full) before a push and in
  CI. Drop the first when the full suite takes under a minute.>
- No magic numbers/strings — extract named constants.

## Conventions
- <UI language / i18n rules.>
- Git: stage named paths only — never `git add -A`/`.`; no dotfiles/dot-dirs unless told.
- Owner: {{OWNER_NAME}}. Never add AI attribution (`Co-Authored-By:`, "by Claude", "Generated with Claude Code") to any file, commit, or PR.
- <Canonical files/patterns: "X is the single place that does Y".>
- <Gotchas: where the code misleads (an old pattern not to copy, a folder that looks unused but
  is not), settings a test needs, anything corrected twice already.>

## Architectural decisions
- Recorded as ADRs in `docs/adr/`, template `~/.claude/templates/adr-template.md`, index `docs/adr/README.md`.
- Significant architectural decision: add an ADR right after the commit that lands it, citing its SHA.

## Docs
- `README.md` — overview, architecture, commands, quality gates.
- Docs change only on request (`~/.claude/guides/features/docs-updates.md`); after a code change, name the doc that needs a line and stop.
- `capabilities.md` — authoritative feature + tech-stack reference; ends with the `DOC-BASELINE` marker.
- `SECURITY.md` — security policy and posture.
- User guide in `docs/user-guides/`. When asked to edit: update `PROGRESS.md`, regenerate `combined.md` / `combined.pdf` via `tools/<guide script>` (PDF only if a guide page changed; always A4).

## Session continuity & memory
- **Handoff:** <handoff file location, if the project uses one>. Read on resume.
- **Memory index:** `~/.claude/projects/<project>/memory/MEMORY.md` — one fact per
  `name.md` file with a one-line pointer in the index.
- When updating any index, create a dedicated `.md` file then add the reference line —
  never inline content into the index; no orphan files.
