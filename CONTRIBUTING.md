# Contributing

## What belongs here

A rule belongs in this pack when it is **project-agnostic** and **earned**:
something went wrong, and the rule is what stops it happening again. Write the
cost next to the rule, the way the existing ones do. A rule with no incident
behind it reads as fussiness and gets deleted by the next person.

A preventive rule — one that stops a well-known failure before it has happened
here — is allowed only with a `*Why:*` line naming the failure it stops. When the
failure does happen, replace `*Why:*` with `*Cost:*`.

A rule does **not** belong here when it is specific to one repository, one
employer, one stack version that will expire quietly, or one person's taste.
Repository-specific rules go in that repository's own `CLAUDE.md`.

## Layout

```
.claude/CLAUDE.md          the global rules; imports core/, lists add-ons
                           with the trigger that loads each one
.claude/guides/core/       rules for every project, always loaded
.claude/guides/stacks/     one language or framework per file
.claude/guides/tools/      one tool per file (ffmpeg, Vite, a database, a
                           CLI), never a section in a stack guide
.claude/guides/features/   one product feature per file (realtime media, AI
                           models), never a section in a core guide
.claude/guides/plugins/    rules that only make sense with that plugin
.claude/guides/addons/     personal preferences the installer asks about
.claude/templates/*.md     ADR and project CLAUDE.md starting points
.claude/bin/runclaude      optional launcher
.claude/statusline.sh      one build for Linux and macOS
install.sh                 detection, substitution, plugins, statusline, auth
```

## Placeholders

Never hard-code a person, a machine or a path. The installer substitutes:

| Placeholder | Filled with |
| --- | --- |
| `{{REPLY_LANGUAGE}}` | the language Claude replies in |
| `{{OWNER_NAME}}` | owner, author, ADR decider |
| `{{OWNER_GITHUB}}` | GitHub handle |
| `{{OWNER_EMAIL}}` | contact email |
| `{{PROJECT_ROOT}}` | where the person's projects live |
| `{{PROJECT_LOCATION_IMPORT}}` | the import line for `addons/project-location.md`, or nothing when the person opts out |
| `{{TEXT_TASKS_GUIDE}}` | the plain-text trigger row's guide: `tools/ask-llm.md`, or `addons/text-tasks-in-claude.md` with `--no-other-models` |

The installer aborts if any `{{UPPER_CASE}}` placeholder survives substitution, so a new placeholder
needs a matching `sed` expression in `install_file()`.

## Which branch

- `main` is for the newest model of each family. Pull requests go here.
- `5.5-and-older` is for Opus 5.5, Sonnet 5.5 and earlier models, and gets bug and
  security fixes only. Fix on `main` first, then copy the commit with
  `git cherry-pick -x`. Never merge `main` into it (ADR-0027).

## Before opening a pull request

```sh
tools/check.sh --changed                # while working: only the gates your changes can affect
tools/check.sh                          # every gate, as CI runs them
bash -n install.sh                      # syntax
shellcheck install.sh .claude/bin/runclaude .claude/statusline.sh   # if available

# a full dry run that touches nothing real
CLAUDE_HOME=/tmp/claude-test ./install.sh \
  --language English --name "Ada Lovelace" --github ada \
  --email ada@example.com --project-root /tmp/claude-test/projects \
  --no-launcher --no-statusline --no-plugins -y
```

Then confirm:

- Re-running the installer is a no-op, not a duplicate. Anything it writes twice
  must be detected and reported as already present.
- Nothing personal ships from inside the pack:
  `grep -rniE "your-name|your-handle|@your-domain|/home/[a-z]" .claude install.sh`
  finds nothing. Author credit in `LICENSE` and `README.md` is deliberate; the
  installed files carry placeholders only.
- Every file the installer replaces is backed up as `<name>.backup-<timestamp>`.
- Nothing outside `~/.claude` changes without an explicit yes — the shell rc,
  the global git identity and any interactive login go through `ask_change`,
  which answers no when there is no terminal and under `-y`.

## Shell portability

The statusline, the launcher, `install.sh` and the `tools/` scripts run
on macOS (bash 3.2, BSD userland, system `python3`) and Linux (bash 5, GNU
coreutils). CI runs the gates on both, with the stock macOS `bash` and
`python3` first on PATH:

- No `declare -A`, no `${var^^}`, no `mapfile`.
- `local` on its own line per variable: `local a="$1" b="$2"` trips `set -u`.
- `export LC_NUMERIC=C` before any `printf %f`, or a comma-decimal locale prints
  `$53,00`.
- Prefer portable regex (`[0-9.][0-9.]*`) over GNU-only forms (`[0-9.]\+`).
