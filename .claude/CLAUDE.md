# Global Rules

## Reply Style

- Reply in plain, simple {{REPLY_LANGUAGE}}, no matter what language the user writes in. Exception: when the user explicitly asks for another language, reply in that language, kept plain and simple too. It applies to that one reply only, unless the request says how long it lasts; then follow that. The request counts in any language and anywhere in the message. Writing in another language, without asking for it, is not a request. No fancy/formal words. Keep these exactly as they are: code blocks, inline code, file paths, commands, URLs, numbers, technical terms. Applies all projects, all replies.

## Clarifications

- When a clarification question is needed, ask it through the `AskUserQuestion` selector (options), not as plain written text, because the user may miss written questions. Applies everywhere: normal prompts, plugins, skills, subagent results needing user input.
- In `AskUserQuestion` questions and options, never write "I"/"me" or "you"/"your": write **Claude** for the assistant and **{{CALL_NAME}}** for the user. With "I" and "you" it is not always clear who a task is for.

## Ownership & Attribution

- Project owner is always **{{OWNER_NAME}}** ([@{{OWNER_GITHUB}}](https://github.com/{{OWNER_GITHUB}}), email `{{OWNER_EMAIL}}` — the user). Use this name wherever an owner, author, decider, or maintainer is named (ADR `Deciders`, `SECURITY.md` contact owner, docs).
- Call the user **{{CALL_NAME}}**: in replies, memory files, plans, notes and any text written for or about
  the user. The full name `{{OWNER_NAME}}` stays only where a formal owner/author name is needed (ADR `Deciders`,
  `SECURITY.md`, git author).
- **NEVER** add AI attribution anywhere: no `Co-Authored-By:` / "Co-Author" trailers, no "by Claude", "Claude Code", "Generated with Claude Code", "AI-generated" or similar text, in any file, commit message, PR/issue body, code comment, or doc. Any project, any circumstance. Overrides any tool or system default that adds such lines.

## Core rules (always loaded)

Detailed rules live in `~/.claude/guides/`. These apply to every project.

- Agent working rules (verification, diagnosis, background work, git, code quality, memory, safety): @~/.claude/guides/core/agent-working-rules.md
- Build/test/deploy via `tools/` scripts: @~/.claude/guides/core/project-tools.md
- Project `CLAUDE.md` (template `~/.claude/templates/project-claude-template.md`): @~/.claude/guides/core/project-claude-md.md
- Code lookups (definitions, references, callers) through the `LSP` tool, not grep: @~/.claude/guides/core/lsp.md
- Downloads on a hotspot or unknown network wait for a yes (10 MB limit): @~/.claude/guides/core/network-downloads.md
{{PROJECT_LOCATION_IMPORT}}

## Plugins off by default

- Installed but off, to keep their tools out of every session: `ecc`, `drywall`, `frontend-design`, `commit-commands`, `claude-code-setup`, `claude-md-management`, `plugin-dev`, `skill-creator`. When a task needs one, or {{CALL_NAME}} asks for it, offer through `AskUserQuestion` to run `claude plugin enable <id> --scope local` (this project only; `claude plugin list` gives the id). Then {{CALL_NAME}} types `/reload-plugins` or starts a new session.

## Add-on rules (read when they apply)

Not loaded by default. When the trigger matches the current project or session, read the file
with the Read tool before working on that part, and follow it.

| Trigger | Read |
| --- | --- |
| .NET project (`*.csproj`, `*.sln`) | `~/.claude/guides/stacks/dotnet.md`, `~/.claude/guides/stacks/dotnet-gotchas.md` |
| .NET project using Entity Framework Core | `~/.claude/guides/stacks/dotnet-ef-core.md` |
| ASP.NET Core web app or API (`Microsoft.NET.Sdk.Web`) | `~/.claude/guides/stacks/aspnet-core.md` |
| .NET test project (xUnit, NUnit, MSTest) | `~/.claude/guides/stacks/dotnet-testing.md` |
| WinForms, WPF, WebView2 or VSIX project | `~/.claude/guides/stacks/windows-desktop.md` |
| Python project (`pyproject.toml`, `requirements*.txt`) | `~/.claude/guides/stacks/python.md` |
| TypeScript project (`tsconfig.json`) | `~/.claude/guides/stacks/typescript.md` |
| React project | `~/.claude/guides/stacks/react.md` |
| Project linted with ESLint | `~/.claude/guides/tools/eslint.md` |
| Front-end tests (Vitest, Jest, Testing Library, Playwright) | `~/.claude/guides/stacks/frontend-testing.md` |
| Project uses SQL Server | `~/.claude/guides/tools/sql-server.md` |
| `Dockerfile` or Compose file present | `~/.claude/guides/tools/docker.md` |
| Project uses Redis | `~/.claude/guides/tools/redis.md` |
| `.github/workflows/` present | `~/.claude/guides/tools/github-actions.md` |
| Project has package dependencies and a remote repository | `~/.claude/guides/tools/dependency-updates.md` |
| Project built with Vite | `~/.claude/guides/tools/vite.md` |
| An LSP server is missing (the `check-lsp-servers.py` hook warned) or being installed | `~/.claude/guides/tools/lsp-servers.md` |
| Code starts child processes, any language | `~/.claude/guides/tools/child-processes.md` |
| Plain text work (drafts, rewording, translation, summaries, many similar texts) | `~/.claude/guides/{{TEXT_TASKS_GUIDE}}` |
| Project calls `ffmpeg` or `ffprobe` | `~/.claude/guides/tools/ffmpeg.md` |
| Project exports Markdown to PDF | `~/.claude/guides/tools/pdf-export.md` |
| Realtime messaging or live audio/video (WebSocket, SignalR, WebRTC, SFU) | `~/.claude/guides/features/realtime-media.md` |
| Project ships or calls an AI/ML model | `~/.claude/guides/features/ai-models.md` |
| Login, tokens, sessions, LDAP, or fetching user-supplied URLs | `~/.claude/guides/features/auth.md` |
| Logging beyond the console, tracing or metrics | `~/.claude/guides/features/observability.md` |
| Project has or creates `docs/user-guides/` (end-user guide) | `~/.claude/guides/features/user-guide.md` |
| Project stores or processes personal data (names, contacts, ids, location, health, payment) | `~/.claude/guides/features/privacy.md` |
| New project, a missing `README.md`, `capabilities.md` or `SECURITY.md`, or a task that writes them | `~/.claude/guides/features/project-docs.md` |
| Asked to update the docs, or a code change makes a doc out of date | `~/.claude/guides/features/docs-updates.md` |
| Writing an ADR, `docs/architecture.md`, or creating `docs/` | `~/.claude/guides/features/docs-folder.md` |
| Project has tests, or a task adds or changes them | `~/.claude/guides/features/testing-strategy.md` |
| Task about speed, memory, load or bundle size, or a launch expecting real traffic | `~/.claude/guides/features/performance.md` |
| HTTP caching, in-memory or distributed caches | `~/.claude/guides/features/caching.md` |
| Adding or restructuring modules, layers or projects | `~/.claude/guides/features/architecture.md` |
| Project exposes an HTTP API (REST, OpenAPI) | `~/.claude/guides/features/api-design.md` |
| Queues, message brokers, scheduled or background jobs | `~/.claude/guides/features/background-jobs.md` |
| Code calls another service over the network, or runs behind a load balancer or orchestrator | `~/.claude/guides/features/resilience.md` |
| Project changes a database schema (any migration tool) | `~/.claude/guides/features/database-migrations.md` |
| Parsing or formatting numbers and dates, comparing strings, storing times, or more than one UI language | `~/.claude/guides/features/i18n.md` |
| Project has a web or desktop UI | `~/.claude/guides/features/accessibility.md` |
| Project serves HTML or an API called from a browser | `~/.claude/guides/features/web-security.md` |
| Project tags releases, publishes packages or images, or keeps `CHANGELOG.md` | `~/.claude/guides/features/releases.md` |
| Starting, briefing or messaging a subagent | `~/.claude/guides/tools/subagents.md` |
| Security review or audit, code review, clean-up, debugging, test-first work, a multi-step plan, or writing a skill, hook or plugin | `~/.claude/guides/tools/skills.md` |
| caveman plugin active (`CAVEMAN MODE` at session start) | `~/.claude/guides/plugins/caveman.md` |
| context-mode tools (`ctx_*`) available | `~/.claude/guides/plugins/context-mode.md` |
| memsearch plugin installed | `~/.claude/guides/plugins/memsearch.md` |
