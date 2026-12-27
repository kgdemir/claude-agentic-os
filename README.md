# Claude Agentic OS — a portable Claude Code setup

**A one-command agentic operating system for [Claude Code](https://claude.ai/code):
global rules, a curated plugin set, persistent per-project memory, a statusline
and an optional project launcher — installed, wired together and kept up to date
by `./install.sh`.**

Claude Code out of the box is a capable coding agent with no opinions. This pack
supplies the opinions: how the agent verifies its work, how it diagnoses a
failure, when it may push, what it may rewrite, where it keeps what it learned.
Most rules here were written after something went wrong, and each records what it
cost. The rest are preventive: each names the well-known failure it stops (a *Why*
line) until an incident gives it a cost.

Nothing in the pack is tied to one person, one machine or one repository. Your
name, GitHub handle, email, reply language and projects folder are placeholders
filled in at install time. The rule that keeps every project in that folder is
optional (`--no-project-location`).

**This branch, `main`, is for Opus 5.6, Sonnet 5.6, Fable 5.2, Haiku 5.5 and later models.**
On an older model it adapts by itself: a hook sends the extra rules in
`guides/models/5.5-and-older.md` and turns caveman on (ADR-0031). For the full older rule set, use
[`5.5-and-older`](https://github.com/kgdemir/claude-agentic-os/tree/5.5-and-older), which gets
bug and security fixes only: add `-b 5.5-and-older` to the `git clone` line (ADR-0027).

```sh
git clone https://github.com/kgdemir/claude-agentic-os.git
cd claude-agentic-os
./install.sh
```

**Works on:** macOS · Ubuntu / Debian · Fedora / RHEL · openSUSE · Arch · WSL2 ·
Windows with Git Bash in part ([what was tested](#windows-git-bash-and-no-admin-installs))
**Needs:** `bash`, `git`. Everything else is offered and installed for you.

---

## Contents

- [Why this exists](#why-this-exists)
- [What you get](#what-you-get)
- [Install](#install)
- [What gets installed where](#what-gets-installed-where)
- [The plugin set](#the-plugin-set)
- [The security-audit skill](#the-security-audit-skill)
- [Memory: one database per project](#memory-one-database-per-project)
- [What the installer changes outside ~/.claude](#what-the-installer-changes-outside-claude)
- [The statusline](#the-statusline)
- [The optional launcher](#the-optional-launcher)
- [Handing text work to other models](#handing-text-work-to-other-models)
- [Windows (Git Bash) and no-admin installs](#windows-git-bash-and-no-admin-installs)
- [Adapting the rules](#adapting-the-rules)
- [Uninstalling and rolling back](#uninstalling-and-rolling-back)
- [Security](#security)
- [Keywords](#keywords)

## Why this exists

An AI coding agent fails in the same few ways on every project:

- It reads a command's output instead of its exit code and reports a broken
  build as green.
- It ships a plausible fix for a bug it never diagnosed, then another, then
  another.
- It rewrites the user guide as a side effect of a one-line fix.
- It stages everything, including a virtual environment.
- It forgets, between sessions, everything it learned about the codebase.

Each of those has a rule in `agent-working-rules.md`, with the incident that
produced it. Install the pack and Claude Code starts every session already
holding them.

## What you get

| Piece | What it does |
| --- | --- |
| **Core rules** (`~/.claude/CLAUDE.md` + `guides/core/`) | loaded in every session: verification, diagnosis, background work, git hygiene, documentation policy, code quality, decision records, safety (secrets, destructive commands, migrations, dependencies), downloads on a phone hotspot or unknown network (ADR-0023) |
| **Add-on rules** (`guides/stacks/`, `tools/`, `features/`, `plugins/`) | read only when the project needs them: .NET, EF Core, ASP.NET Core, .NET and front-end testing, Windows desktop, Python, TypeScript, React, ESLint, Vite, SQL Server, Docker, Redis, GitHub Actions, dependency updates, auth, observability, privacy, testing strategy, performance, caching, end-user guides, architecture, API design, background jobs, resilience, database migrations, i18n, accessibility, web security, releases, child processes, handing plain text to other models, ffmpeg, PDF export, realtime media, AI models, which skill or review tool fits a task, plugin-specific rules |
| **Plugin set** | caveman, context-mode, drywall, ECC, memsearch — installed, auto-updating, ECC and seven rarely used ones left off — plus 17 named plugins from Anthropic's official marketplace |
| **Security-audit skill** | Cloudflare's `security-audit` skill in `~/.claude/skills/`, installed with the `skills` CLI |
| **Per-project memory** | memsearch, with a separate database per project so facts never cross repositories |
| **Statusline** | model, effort, context remaining, session cost, burn rate, git branch with +/− counts |
| **Templates** | an ADR template, a C4 architecture template and a project `CLAUDE.md` template |
| **Hooks** (warn; two block: a new agent near a usage limit, a download on a hotspot) | remind Claude: subagent briefs without `Goal:`/`Files:`/`Done:`, shell commands that break a rule (blanket `git add`, plain force push, `reset --hard`, AI attribution, unpiped gates, secrets in the staged diff, `memsearch` run below the project root (ADR-0022)), language servers that cannot start (with the setup guide's rules), prompts that name an off plugin or its skills, agents and commands (Claude offers to turn it on; ADR-0025), and text searches for a code symbol that the `LSP` tool should answer (ADR-0016); stop a new subagent near the 5-hour or weekly limit (ADR-0015); stop a download command on a phone hotspot or a network not listed as a main line until Claude asks and you say yes, letting under 10 MB through (ADR-0023); log memory, guide, skill and agent use, to find what is worth grouping or turning off (ADR-0012) |
| **Launcher** (optional) | `runclaude <project>` — installs missing tooling, prepares the venv, fast-forwards a clean default branch, lists stray memsearch indexes, opens Claude |
| **ask-llm** (with the launcher) | hands plain text work (drafts, translation, summaries) to Gemini, OpenRouter's free models, OpenAI or a local Ollama model, never code (ADR-0019); `ollama-pick` offers the most used local models that fit the GPU (ADR-0021) |

## Install

```sh
./install.sh
```

It detects your operating system and package manager, reads your name, GitHub
handle and email from `gh` when you are signed in, asks for whatever it could
not detect, and writes the filled-in rules to `~/.claude/`. Re-running is safe:
any file it would overwrite is copied to `<name>.backup-<timestamp>` first.

Non-interactive:

```sh
./install.sh --language English --name "Ada Lovelace" --github ada \
             --email ada@example.com --project-root ~/projects \
             --with-plugins --with-security-audit --with-statusline --install-deps -y
```

| Option | Meaning |
| --- | --- |
| `--language` | Language Claude replies in (default `English`) |
| `--name` | Name used as owner, author and ADR decider |
| `--call-name` | Name Claude calls you by in replies and questions (default: the first word of `--name`) |
| `--github` | GitHub username |
| `--email` | Contact email; defaults to your GitHub address, or the `id+login@users.noreply.github.com` form when your address is private |
| `--project-root` | Where your projects live (default `~/claude`) |
| `--with-project-location` / `--no-project-location` | Import the add-on rule that keeps every project under `--project-root` and asks which one to load when Claude starts elsewhere (`-y`: on), or leave it out |
| `--main-networks <a,b>` | Wi-Fi or connection names of your main lines, written to `~/.claude/main-networks.txt`; any other network then counts as unknown and downloads wait for a yes (asked only where `nmcli` exists, and on Windows; ADR-0023) |
| `--with-other-models` / `--no-other-models` | Let Claude hand plain text work to Gemini, OpenRouter, OpenAI or a local model through `ask-llm`, which comes with the launcher (`-y`: the earlier choice, else on), or keep it inside Claude ([below](#handing-text-work-to-other-models)) |
| `--with-launcher` / `--no-launcher` | Install the optional launcher, or skip the question |
| `--with-statusline` / `--no-statusline` | Install the statusline, or skip the question |
| `--with-plugins` / `--no-plugins` | Install the plugin set, or skip the question |
| `--with-security-audit` / `--no-security-audit` | Install the `security-audit` skill, or skip the question (`-y`: off) |
| `--install-deps` / `--no-deps` | Install every missing tool (`python3`, `claude`, `jq`, `npm`, …) without asking, or never |
| `-y`, `--yes` | Accept every detected default, ask nothing |
| `--prune-backups <N>` | Only clean up: keep the newest N `.backup-<timestamp>` sets in the pack's folders, list the rest and delete them after you type `yes`; never with `-y` or without a terminal; installs nothing |

The installer refuses rather than writing a blank if a required detail is
missing and it cannot ask — for example in a pipeline with no `gh` session.

It never writes a credential. The only environment values it sets are
`CAVEMAN_DEFAULT_MODE`, `CLAUDE_CODE_AUTO_COMPACT_WINDOW` (below) and, if you
ask for it, `ECC_DISABLED_HOOKS`.

It also fills in five settings a fresh machine otherwise needs by hand, and
only when `settings.json` does not already carry them:

| Setting | Value | Why |
| --- | --- | --- |
| `includeCoAuthoredBy` | `false` | stops Claude Code appending a `Co-Authored-By` trailer to your commits |
| `effortLevel` | `medium` | a default instead of none |
| `theme` | `dark` | a default instead of none |
| `subagentPromptCacheTtl` | `1h` | subagent and background caches otherwise expire after 5 idle minutes, and the next request re-pays the agent's whole history; a 1h cache write costs about 2x base input (5m: 1.25x), and `1h` is ignored while a subscription is in overage |
| `env.CLAUDE_CODE_AUTO_COMPACT_WINDOW` | `250000` | every request re-reads the whole conversation; compacting at 250k tokens keeps that cost bounded |

## What gets installed where

```
~/.claude/CLAUDE.md              global rules; imports the core guides and lists
                                 each add-on with the trigger that loads it
~/.claude/guides/
  core/                          always loaded, every project
    agent-working-rules.md       verification, diagnosis, background work, git,
                                 code quality, decisions and memory
    project-tools.md             repeatable commands live in tools/ scripts
    project-claude-md.md         each project keeps its own CLAUDE.md
    lsp.md                       code lookups through the LSP tool, not grep
    network-downloads.md         downloads on a hotspot or unknown network wait
                                 for a yes; 10 MB limit
  stacks/                        read when the project uses that stack
    dotnet.md                    .NET conventions (test gate, warnings as errors,
                                 async, HttpClient, options, logging, packages)
    dotnet-gotchas.md            .NET traps that fail silently
    dotnet-ef-core.md            EF Core traps, tracking, N+1, migrations, raw SQL
    dotnet-testing.md            real database in tests, cross-OS fakes, mocks
    aspnet-core.md               antiforgery, CORS on errors, idempotency, deploy config
    windows-desktop.md           WinForms/WPF/WebView2: UI thread, runtime, Linux builds
    python.md                    venv, pinned deps, ruff/pytest, timeouts, python -I
    frontend-testing.md          Node parity in CI, scoped jsdom, role queries
    typescript.md                strict config, type-check gate, runtime validation
    react.md                     React lint plugins, render-loop guards, keys, XSS
  tools/                         read when the project uses that tool
    eslint.md                    flat config baseline, zero warnings, typed linting
    vite.md                      chunk grouping and size budget
    child-processes.md           pipe and kill traps, any language
    ffmpeg.md                    ffmpeg/ffprobe traps (duration, option order)
    pdf-export.md                Markdown-to-PDF build and checks (always A4)
    sql-server.md                collations, parameters, certificates, transactions
    docker.md                    buildable Dockerfiles, pinned tags, no secrets, healthchecks
    redis.md                     honest fallback, one connection, TTLs, no KEYS
    github-actions.md            SHA-pinned actions, least privilege, no script injection
    dependency-updates.md        Dependabot/Renovate grouping, majors one at a time
    skills.md                    which skill, review command or plugin to use for a task
    subagents.md                 the brief, cache lifetime, usage limits
    lsp-servers.md               check and install language servers for the LSP tool
  features/                      read when the project has that feature
    realtime-media.md            WebSocket, SignalR, WebRTC, SFU: docs and hub rules
    ai-models.md                 model docs, output coverage, timeouts, GPU pins
    auth.md                      SSRF on every hop, JWT, rate limits, LDAP, cookies
    observability.md             tokens out of logs, log injection, error routing
    architecture.md              inward dependencies, feature folders, enforced boundaries
    api-design.md                OpenAPI contract, breaking-change check, pagination
    background-jobs.md           outbox, idempotent consumers, dead letters, single run
    resilience.md                timeouts, safe retries, breakers, liveness vs readiness
    database-migrations.md       expand/contract, batched backfills, UTC, online indexes
    i18n.md                      invariant vs user culture, Turkish-I, UTC, resources
    accessibility.md             WCAG 2.2 AA: names, keyboard, focus, contrast, axe
    web-security.md              HSTS, CSP, headers, CORS, uploads, OWASP Top 10
    releases.md                  Conventional Commits, SemVer, Keep a Changelog
    privacy.md                   personal data: minimise, retention, erasure, no PII in logs
    testing-strategy.md          test pyramid, real dependencies, flaky tests, coverage,
                                 affected tests while working, full suite before a push
    performance.md               measure first, budgets, percentiles, profiling, load tests
    caching.md                   TTLs, keys, private responses, stampede, fallback
    user-guide.md                docs/user-guides/ pages, combined.md and the PDF
    project-docs.md              README.md, capabilities.md, SECURITY.md
    docs-updates.md              docs change on request; baseline marker
    docs-folder.md               docs/adr/ and docs/architecture.md (C4)
  models/
    5.5-and-older.md             sent by follow-model.py on older models
  plugins/                       read when that plugin is active
    caveman.md                   terse reply style
    context-mode.md              sandboxed tool output
    memsearch.md                 one memory database per project
  addons/                        imported only when chosen at install
    project-location.md          every project under --project-root
~/.claude/templates/
  adr-template.md                architecture decision record
  architecture-template.md       C4 context and container diagrams (Mermaid)
  project-claude-template.md     starting point for a project CLAUDE.md
~/.claude/bin/
  runclaude                      optional launcher (only with --with-launcher)
  ask-llm                        text tasks to other models (with the launcher)
  ask-llm-web                    the same through the ChatGPT or Gemini web page
  ollama-pick                    local models that fit this GPU and disk, most used first
~/.claude/hooks/
  check-agent-brief.py           PreToolUse hook on the Agent tool: warns on a
                                 subagent brief without Goal:/Files:/Done:
                                 lines (Explore, claude-code-guide,
                                 statusline-setup and forks exempt); blocks a
                                 new agent near the 5-hour or weekly limit the
                                 statusline saves; needs python3
  check-bash-command.py          PreToolUse hook on Bash: warns when a command
                                 breaks a rule; on git commit it scans the
                                 staged diff and names only the file and kind
                                 of a likely secret; blocks a download on a
                                 hotspot or unknown network (reads nmcli,
                                 or netsh on Windows);
                                 --network, --add-network, --metered-command
  log-usage.py                   PostToolUse hook on Read|Skill|Agent|Task and
                                 UserPromptSubmit hook: appends memory, guide,
                                 skill and agent use to append-only logs
                                 (memory/.access.log, ~/.claude/usage/*.log);
                                 --report memory|guides|plugins totals them
  check-lsp-servers.py           SessionStart hook: warns when an enabled LSP
                                 plugin's language server is not on PATH, and
                                 adds the text of guides/tools/lsp-servers.md
  check-plugin-mention.py        UserPromptSubmit hook: a prompt naming a plugin
                                 that is off, or one of its skills, agents or
                                 commands, gets Claude to offer turning it on;
                                 one naming an on item or "all tools" gets
                                 Claude to use them
  follow-model.py                SessionStart and PostModelSwitch hook: on 5.5
                                 and older models sends the text of
                                 guides/models/5.5-and-older.md and turns
                                 caveman on; turns it off on newer ones
  check-symbol-search.py         PreToolUse hook on Bash and Grep: warns (never
                                 blocks) when grep, rg, git grep or the Grep
                                 tool searches for one code identifier in
                                 files whose language server can start
~/.claude/skills/security-audit/ the security-audit skill (only with --with-security-audit)
~/.claude/skill-backups/         earlier copies of that skill, as .tar.backup-<timestamp>
~/.claude/statusline.sh          statusline for this OS (only with --with-statusline)
~/.claude/settings.json          merged, never overwritten; backed up first
~/.claude/main-networks.txt      main lines, one name per line (only with
                                 --main-networks or an answer to the question)
```

## The plugin set

With `--with-plugins` (the interactive default is yes) the installer adds six
marketplaces, installs the plugins listed below, enables most of them, and sets
`autoUpdate` so later versions arrive on their own:

| Plugin | Source | What it adds |
| --- | --- | --- |
| caveman | `JuliusBrussee/caveman` | terse reply style; `ultra` on 5.5 and older models, off on newer ones |
| context-mode | `mksglu/context-mode` | sandboxed search/execute tools that keep raw output out of the context window |
| drywall | `nikhaldi/drywall` | duplicate-code detection |
| ecc | `https://github.com/affaan-m/ECC.git` | a large agent, skill and hook collection |
| memsearch | `zilliztech/memsearch` | searchable session memory, one database per project |
| 17 named plugins | `anthropics/claude-plugins-official` | review and workflow: `code-review`, `pr-review-toolkit`, `code-simplifier`, `feature-dev`, `commit-commands`, `superpowers`, `frontend-design`; security: `security-guidance`; Claude setup: `claude-code-setup`, `claude-md-management`, `plugin-dev`, `skill-creator`; MCP and LSP tools: `context7`, `github`, `playwright`, `typescript-lsp`, `csharp-lsp` |

For the first five, the catalog is read from each marketplace rather than
hard-coded, so a plugin an upstream repository adds later is installed too,
without a change here. The official marketplace publishes over 300 plugins, so
only the named ones are installed (ADR-0011); a name it no longer publishes is
reported and skipped. Claude Code ships and updates that marketplace itself, so
no `autoUpdate` entry is written for it. Which of these tools to use for which
task is in `guides/tools/skills.md`.

Eight plugins are installed but left off: `ecc`, `drywall`, `frontend-design`, `commit-commands`, `claude-code-setup`, `claude-md-management`, `plugin-dev`, `skill-creator`. Together they add about
48K tokens of skill, agent and tool lists to every session, ECC alone about
45K, and a month of usage logs showed them almost never used. The installed
`CLAUDE.md` names them, so Claude offers `claude plugin enable <id> --scope local`
when a task needs one; it lands in the project's `.claude/settings.local.json`
and takes effect after `/reload-plugins` or a new session (ADR-0024). The
list is `PLUGINS_OFF` in `install.sh`. A plugin that already has an on/off
setting in `~/.claude/settings.json` keeps it on a re-run.

It needs the `claude` CLI and `python3`. If either is missing the installer says
what it is for and offers to install it — `python3` through your package
manager, `claude` through `curl -fsSL https://claude.ai/install.sh | bash` — and
only skips the step if you decline. `--install-deps` answers yes to all of them,
`--no-deps` answers no and just prints the command. The same offer covers `npm`
when `ccusage` is wanted for the statusline. Re-running installs nothing twice:
a marketplace or plugin already there is reported as present.

An LSP plugin only names its language server; the program is installed on its
own. The same offer covers both: `typescript-language-server` for
`typescript-lsp`, and `csharp-ls` for `csharp-lsp` (`dotnet tool install --global
csharp-ls`, needs the .NET SDK; it lands in `~/.dotnet/tools`, which must be on
`PATH`). csharp-ls 0.29.0 and later build only for .NET 11, so below SDK 11 the
installer pins the last .NET 10 build: `dotnet tool install --global csharp-ls --version 0.28.0`.
Without its server the `LSP` tool cannot start, and the
`check-lsp-servers.py` hook says so at session start (ADR-0013).

The TypeScript server drives TypeScript's `tsserver`, which TypeScript 7 (the
native port) does not ship. So it is installed in its own folder with
TypeScript 6 beside it, `npm install --prefix ~/.local/share/ts-lsp
typescript-language-server@6 typescript@6` (needs `npm`), and linked as
`~/.local/bin/typescript-language-server`. A project and a global `tsc` on
TypeScript 7 are left alone; the server falls back to its own TypeScript 6 for
them. The installer warns when another copy comes first on `PATH`.

Two settings are written for you:

- `CAVEMAN_DEFAULT_MODE=off`. `hooks/follow-model.py` turns caveman on at its `ultra` level when the
  session runs on 5.5 or an older model (ADR-0031).
- `ECC_DISABLED_HOOKS`, which the installer asks about. ECC's gateguard hooks
  interrupt before an edit, a read/write and a shell command to demand a cited
  fact. On a machine you own that is mostly a nag, so the installer offers the
  three ids that turn them off and leaves the rest of ECC running. An empty
  answer keeps every hook.

Everything lands in `~/.claude/settings.json` (backed up first), beside whatever
is already in that file.

## The security-audit skill

With `--with-security-audit` (asked in a terminal, default yes; off under `-y`)
the installer installs Cloudflare's
[`security-audit`](https://github.com/cloudflare/security-audit-skill) skill.
It has no plugin marketplace, so it uses the upstream install path, the `skills`
npm CLI, pinned to the version in `SKILLS_CLI_VERSION` in `install.sh`:

- The CLI runs with a throwaway `HOME` and `CLAUDE_CONFIG_DIR` and with
  telemetry off (`DISABLE_TELEMETRY=1`, `DO_NOT_TRACK=1`), so it writes nothing
  of yours.
- The result is compared with `~/.claude/skills/security-audit`. Unchanged:
  left alone. Changed: the old copy is saved as
  `~/.claude/skill-backups/security-audit.tar.backup-<timestamp>`, outside
  `skills/` so it does not load as a second skill, then replaced.
- It needs `npx` (offered through your package manager as `npm`), git and
  network access to npm and GitHub. If the CLI fails, its output is printed and
  the rest of the install goes on.

Re-running the installer is what updates the skill. The skill gives security
guidance by default and runs its full multi-phase audit only when you ask for
one (`guides/tools/skills.md`).

## Memory: one database per project

Facts Claude learns are kept per project, never in one shared pile:

- `~/.claude/projects/<project>/memory/` — one fact per `name.md`, with a
  one-line pointer in `MEMORY.md`. The index holds pointers, never content, and
  no file is left unreferenced.
- **Each project gets its own memsearch database.** A shared database mixes
  unrelated repositories and answers a question about one codebase with a fact
  from another. The rule is in `guides/plugins/memsearch.md`.
- Memory is context, not truth: anything a stored note claims about the code is
  verified against the code before it is acted on.

## What the installer changes outside ~/.claude

Four things live outside the rules directory. Each is asked about separately,
and each answers **no** when there is no terminal or when you passed `-y`, in
which case the exact command is printed for you to run yourself:

| Change | What happens |
| --- | --- |
| **Sign in to Claude Code** | `claude auth status` is checked; if you are signed out it offers `claude auth login`, because plugins install fine and then the first session stops at a login screen |
| **Sign in to GitHub** | same for `gh auth login`; without it Claude cannot open a pull request, read an issue or clone a private repository for you |
| **Global git identity** | if `git config --global user.name/user.email` differs from what you entered, it offers to set them |
| **Shell rc** | with the launcher, it offers to append `CLAUDE_ROOT` and the `runclaude` function to `~/.zshrc`, `~/.bashrc` or `~/.profile`, between `# >>> claude rules pack` markers; the rc file is backed up first |

## The statusline

Shows directory, git branch with +added/−deleted counts, model, effort, context
remaining, session cost and burn rate. One build, `statusline.sh`, runs on Linux and macOS
(bash 3.2, GNU or BSD date, coreutils timeout or perl alarm); the installer copies
it to `~/.claude/statusline.sh`, and registers it in `~/.claude/settings.json`,
keeping every other setting already in that file. On Windows it is registered as
`bash "C:/.../statusline.sh"`; see [Windows](#windows-git-bash-and-no-admin-installs)
for what was tested there.

Its tools are all optional, and it degrades rather than failing:

| Tool | What it adds | Without it |
| --- | --- | --- |
| `jq` | proper JSON parsing | a grep/sed fallback runs; context bar and costs are skipped |
| `git` | branch name, +added/−deleted | that segment is omitted |
| `ccusage` | "Xh Ym until reset" with the block's cost and tokens | that segment is omitted; this is the one figure Claude Code does not report itself |
| `perl` | bounds how long `ccusage` may run | only needed where coreutils `timeout` is missing |

The installer lists whichever are missing, explains each, and offers to install
them with your package manager — including `npm` itself when `ccusage` is wanted
and npm is absent.

Both builds set `LC_NUMERIC=C`. Without it a comma-decimal locale prints the
session cost as `$53,00`.

## The optional launcher

`runclaude` is installed to `~/.claude/bin/runclaude`, beside the rules rather
than in your projects folder, and so is its memsearch virtual environment
(`~/.claude/.venv`; override with `CLAUDE_VENV`). The projects root stays for
projects and reaches the launcher as `CLAUDE_ROOT`.

It opens a project, installs missing tooling (git, gh, jq, uv, node,
bun, .NET SDK, Claude Code) through whichever package manager the machine has,
sets up a memsearch virtual environment, and fast-forwards the repository's
default branch. It supports macOS and Linux.

On every launch it upgrades the `memsearch` Python package in that venv
(`uv pip install --upgrade "memsearch[onnx]"`, about 1s when nothing changed).
The plugin updates itself through the marketplace, but the package does not, and
the plugin's start-up hook prints `UPDATE: ... available` while PyPI is ahead.
A failed upgrade only warns when a copy is already installed.

It is opt-in because it installs software and touches your working tree. What it
will and will not do:

- It installs packages **without a further prompt**, using Homebrew on macOS
  (installing Homebrew itself if absent) or `sudo apt/dnf/zypper/pacman` on Linux.
- It pulls **only** when you are already on the default branch and the working
  tree is clean, and only as a fast-forward. It never switches branches for you.
- It puts the native Claude Code (`~/.local/bin`) first on `PATH`, after nvm
  and Homebrew have loaded, so another copy never starts instead. When an npm
  global `@anthropic-ai/claude-code` sits beside it, it **uninstalls that copy**:
  the two fight over updates. The copy stays while a session runs from it, and
  when its folder needs `sudo` only the command is printed (ADR-0014).
- It mirrors `GITHUB_PERSONAL_ACCESS_TOKEN` into `GH_TOKEN` when that variable is
  set, so `gh` and git authenticate without an interactive login. It never writes
  that token anywhere.
- It **lists** stray memsearch indexes: a `.memsearch/` below the project root
  left by a run from a subfolder. It prints an `rm -rf` command and never
  deletes anything; a folder holding `memory/` notes is listed apart and left
  out of that command. A new session's system prompt asks Claude to raise them,
  with a count and a `find` command, never the paths found (ADR-0022).

Skip it if you would rather manage your own tooling; the rules work without it.

## Handing text work to other models

With the launcher, `~/.claude/bin/ask-llm` lets Claude hand plain text work to a
cheaper model and keep its own plan usage for the code (ADR-0019). The add-on rule
`guides/tools/ask-llm.md` tells Claude when: a draft, translation, rewording or
summary that needs no project knowledge, big enough to write straight to a file.
It is **never** used for code, tests, scripts, commands, configuration or reviews.

To keep all text with Anthropic, answer no at the installer's question or pass
`--no-other-models`. The trigger row then points to
`guides/addons/text-tasks-in-claude.md` instead: plain text work goes to a Haiku
subagent, no other model or chat page sees it, and the installer leaves out `llm`
and the local model step (ADR-0026). A later `-y` run keeps that choice. Without
the launcher, which brings `ask-llm`, the row points there too.

```bash
ask-llm "Translate to English:" < notes.md          # Gemini, then OpenRouter free, then OpenAI;
                                                    # with no API key, the ChatGPT, then Gemini web page
ask-llm --out draft.md "Write release notes for:" < changes.txt
ask-llm --private "Summarise:" < payslip.txt         # local Ollama only, never a remote model
ask-llm --web chatgpt "Reword this politely: ..."   # the ChatGPT or Gemini web page
```

- **Default chain:** `gemini-3.5-flash`, `openrouter/openrouter/free` (OpenRouter's
  router over its free models), `gpt-5.4-mini`. A model with no key, a used-up free
  limit, an error or an empty answer is skipped, and the one that answered is named.
  Change it with `ASK_LLM_CHAIN` (space-separated `llm` model ids).
- **No API key at all:** when no key for Gemini, OpenRouter or OpenAI is set, in
  `llm`'s key file or as `LLM_GEMINI_KEY`, `OPENROUTER_KEY` or `OPENAI_API_KEY`,
  the default chain goes to the ChatGPT web page, then the Gemini one, and says so
  on stderr (ADR-0020). `--private`, `--model` and `ASK_LLM_CHAIN` never do.
- **Keys:** the installer offers the `llm` CLI 0.38 with its Gemini, Ollama and
  OpenRouter plugins (`uv tool install`, versions pinned in `install.sh`). Set the
  keys you have once: `llm keys set gemini`, `llm keys set openrouter`,
  `llm keys set openai`. They stay in `llm`'s own key file.
- **`--private`:** only a local `ollama/<name>` model. It refuses any other model, so
  private text never leaves the machine. The model is `ASK_LLM_LOCAL_MODEL`, else the
  one saved in `~/.claude/ask-llm/local-model`, else `ollama/llama3.2:3b` (small enough
  for a 4 GB GPU). Needs `ollama serve`. Local models get `-o think false`, so thinking
  models answer without their reasoning.
- **Choosing the local model:** `ollama-pick [--top N] [--json]` reads the NVIDIA GPU's
  memory (on a Mac the shared memory, elsewhere the RAM) and the free disk, fetches the
  live list from ollama.com, most pulled first, and prints the biggest size of each
  model updated within a year whose file fits in 85% of that memory. Embedding and
  single-purpose models (code, OCR, translation, ...) are left out. `ollama-pick
  --install <model>` pulls it and saves it as the `--private` model. The installer
  shows the top 3 and asks; Claude offers them once per session when none is in use,
  and pulls only after a yes (ADR-0021).
- **`--web chatgpt|gemini`:** runs `ask-llm-web`, which types the prompt into the
  site's page in Chrome with Playwright (through `uv run --script`) and returns the
  answer. Both sites answer guests; `--login` keeps a login in
  `~/.claude/ask-llm-web/<site>` for better models. Automating these pages is likely
  against both sites' terms and can get an account banned, and the pages change
  without notice, so once a key is set Claude uses `--web` only when you ask.

## Windows (Git Bash) and no-admin installs

The pack was set up once by hand on a corporate Windows 11 PC with no admin
rights, under Git Bash, where `python` and `python3` were both Python 3.13. At
that time `install.sh` did none of the Windows parts, so files, hooks and settings
were copied and merged by hand. Only the points below were tested there.

**Works as it is**

- The rules, guides and templates, once the placeholders are filled in.
- Six of the seven hooks (`follow-model.py` came later and has not run on Windows), registered as `python "C:/Users/<user>/.claude/hooks/<name>.py"`
  and fed sample events through a pipe: each exited 0, and the warning hooks
  printed valid JSON.
- `statusline.sh` under Git Bash, fed sample JSON: exit 0, with user, folder,
  branch, model, cost and cost per hour. It was not registered there; the PC kept
  its own statusline.
- The base settings `effortLevel`, `subagentPromptCacheTtl`, `env` and
  `attribution`.
- `claude plugin marketplace add` and `claude plugin install` for every plugin
  chosen.
- Per-user installs with no admin rights: `dotnet tool install -g` (into
  `~/.dotnet/tools`), `pip install --user`, `npm install --prefix`,
  `uv tool install`, and the user `PATH` set from PowerShell with
  `[Environment]::SetEnvironmentVariable('Path', <old user path> + ';' + <folder>, 'User')`.
- Already on that PC: `jq`, `claude`, `uv`, the .NET 10 SDK (10.0.401), `node`
  and `python`.

**Works with a manual step**

- Hook commands need an absolute path.
- `typescript-language-server` gets no `~/.local/bin` link on Windows. Install it
  with `npm install --prefix ~/.local/share/ts-lsp typescript-language-server@6
  typescript@6` and add `%USERPROFILE%\.local\share\ts-lsp\node_modules\.bin`
  to the user `PATH`. It reported version 6.1.0.
- `csharp-ls` 0.24.0 works there (`dotnet tool install -g csharp-ls --version
  0.24.0`). 0.29.0 and 0.30.0 fail: they build only for .NET 11. 0.25 to 0.28
  were not tried on Windows; the version the installer pins elsewhere, 0.28.0,
  was tested on Linux only.
- The memsearch plugin also needs `python -m pip install --user memsearch`.
- The github plugin needs a GitHub token in `GITHUB_PERSONAL_ACCESS_TOKEN`;
  without one its MCP server fails with "Authorization header is badly
  formatted". `gh` was not installed there.
- After installing plugins or language servers, start a new session or type
  `/reload-plugins`.
- drywall warned that its `package.json` sets `overrides`, so the packages it
  lists were not installed.
- ECC's GateGuard blocked the first PowerShell command.

**Did not work**

- The download guard: the hook read the network only with `nmcli`, which
  Windows does not have, so it always said "open".

**Not tried there**

`runclaude`, `lsp-setup`, `ollama-pick`, `ask-llm`, `ask-llm-web`, the
`security-audit` skill, the project-location add-on, the git identity setup and
the main-networks list.

**Changed since, never run on Windows**

These came out of that install (ADR-0026). Each was checked on Linux only, so
treat it as untested on Windows.

- `install.sh` treats Git Bash (`MINGW*`, `MSYS*`) as Windows: it writes
  `C:/` paths for `~/.claude` and the projects folder, runs its own Python as
  `python` (`python3` there is often the Microsoft Store alias), registers the
  hooks as `python -X utf8 "C:/.../hooks/<name>.py"` and the statusline as
  `bash "C:/.../statusline.sh"`, and skips the launcher, `ask-llm` and
  `lsp-setup` with a note pointing here. A hook set up by hand for the same
  script is replaced, not registered twice. Checked by `tools/test-install.sh`
  with a fake `uname`, `cygpath` and Store-alias `python3`.
- `-X utf8` in the hook commands, and `PYTHONUTF8=1` for the installer's own
  Python: before 3.15, Python on Windows reads piped input and files in the
  ANSI code page (cp1254 on Turkish Windows). In a simulation with that code
  page, a prompt holding `Ş` or `Ğ` made the hooks skip their checks without a
  word.
- The download guard reads the Wi-Fi in use and the cost of its profile with
  `netsh wlan show interfaces` and `netsh wlan show profiles name=<SSID>`,
  started by its full path in `System32`, with no PowerShell or `cmd` in
  between. A `Fixed` or `Variable` cost counts as metered; phone names and
  `main-networks.txt` work as on Linux, and the installer asks for main lines
  on Windows too. Only Wi-Fi is read: a wired line or USB tethering counts as
  "open", and so does a stopped Wi-Fi service (`wlansvc`). Any other netsh
  failure, such as missing location access on newer Windows 11 builds, counts
  as "unknown" once main lines are listed. The cost label is read only from
  English output; when the profile lookup fails, the phone-name check still
  runs. Tested with a stub `netsh`.
- `ask-llm` on Windows stays untested; the installer leaves it out there.

## Adapting the rules

The guides are ordinary Markdown, meant to be edited. Three things to know before
you cut something:

- Core guides are imported into every session; add-on guides cost nothing
  until their trigger in `~/.claude/CLAUDE.md` matches. A rule for one stack,
  tool, feature or plugin belongs in its own add-on file, not in a core guide.
- Each rule in `agent-working-rules.md` and `dotnet-gotchas.md` carries a note of
  what it cost when it was learned, or a *Why* line when it is preventive. A rule that looks like fussiness usually has
  a broken build behind it.
- `react.md`, `eslint.md` and `vite.md` are version-sensitive and say so at the top. The pinned versions
  expire; the reasoning does not.

## Uninstalling and rolling back

Every file the installer replaces is kept as `<name>.backup-<timestamp>` in the
same directory, `settings.json` included; a file whose content would not change
is left alone and not backed up. Guides from the old flat layout
(`~/.claude/guides/<name>.md`) are moved aside the same way. To undo a run, move
the backups back.
To drop the plugins: `claude plugin uninstall <plugin>@<marketplace>` and
`claude plugin marketplace remove <marketplace>`. To drop the rules, delete
`~/.claude/CLAUDE.md`, `~/.claude/guides/` and `~/.claude/templates/`. To unwire
the launcher, delete the block between the `# >>> claude rules pack` and
`# <<< claude rules pack` markers in your shell rc.
Old backups pile up over many runs; `./install.sh --prune-backups 3` keeps the
newest three sets and asks before deleting the rest.

## Security

The installer can install operating-system packages, run the Claude Code
installer, add third-party plugin marketplaces with auto-update on, touch your
shell rc and set your global git identity — each after asking.
[SECURITY.md](SECURITY.md) lists exactly what it can and cannot do, and how to
report a problem.

## Working on the pack

| Command | What it does |
| --- | --- |
| `tools/check.sh` | every gate, side by side: before a push; CI (`.github/workflows/ci.yml`) runs the same script |
| `tools/check.sh --changed` | only the gates the uncommitted changes can affect: while working and before a commit; `--list` names them (ADR-0029) |
| `tools/test-check.sh` | checks which gates `--changed` picks for each kind of path |
| `tools/test-install.sh` | runs `install.sh -y` in throwaway homes, on Linux and as Git Bash with stub `uname`, `cygpath` and a Store-alias `python3`: paths, hook commands, the plain-text row (ADR-0026) |
| `tools/test-hooks.sh` | feeds sample events to the hooks; each warn, block or log case has a silent twin, a stub `nmcli` and a stub `netsh` fake the network, and the usage reports are checked |
| `tools/test-ask-llm.sh` | runs `ask-llm` against a stub `llm` (chain, empty answers, `--private`, missing tools) and `ask-llm-web`'s answer wait against a fake page |
| `tools/test-ollama-pick.sh` | runs `ollama-pick` against pages shaped like ollama.com's and stub `nvidia-smi` and `ollama` (parsing, fit, disk, install) |
| `tools/check-guides.sh` | each add-on rule has a `*Cost:*`/`*Why:*` line, pack paths resolve, each add-on has a trigger row, YAML blocks parse, no project name from the local `tools/leak-names.local` appears |
| `tools/check-values.sh` | settings values quoted in the docs match `install.sh`, the download limit quoted in the guide and `CLAUDE.md` matches the hook, and the pinned csharp-ls version quoted here and in the LSP guide matches `lsp-setup` |
| `tools/sync-live.sh [--dry-run]` | copies changed rules, templates and hooks into your live `~/.claude` with backups, using your install answers from the gitignored `tools/sync-live.local`; never edits `settings.json` and reports hooks still to register with `./install.sh` |

## Contributing

Rules are welcome when they are project-agnostic and earned — see
[CONTRIBUTING.md](CONTRIBUTING.md) for what belongs here, the placeholder
contract and the shell-portability rules.

Maintained by Kerim Gökhan DEMİR ([@kgdemir](https://github.com/kgdemir)).
Licensed MIT.

## Keywords

Claude Code setup · Claude agentic OS · agentic operating system · AI coding
agent rules · `CLAUDE.md` template · Claude Code plugins · Claude Code
marketplace · Claude Code statusline · Claude Code memory · agent memory per
project · memsearch · context-mode · caveman plugin · ECC plugin · drywall ·
AI agent guardrails · LLM coding standards · architecture decision records ·
ADR template · dotfiles for Claude Code · macOS Linux WSL installer
