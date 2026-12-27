# Architecture Decision Records

Template: `~/.claude/templates/adr-template.md`. One file per decision, never
renumbered; an accepted ADR is superseded, not rewritten.

| ADR | Title | Status | Date |
| --- | --- | --- | --- |
| [0001](0001-template-claude-md-with-imported-guides.md) | One template CLAUDE.md that imports per-topic guides | accepted | 2026-09-24 |
| [0002](0002-installer-merges-backs-up-and-asks.md) | The installer merges, backs up and asks before changing anything outside ~/.claude | accepted | 2026-09-24 |
| [0003](0003-plugin-set-installed-whole-with-auto-update.md) | Install every plugin from five marketplaces, with auto-update on | accepted | 2026-09-24 |
| [0004](0004-one-memsearch-database-per-project.md) | One memsearch database per project | accepted | 2026-09-24 |
| [0005](0005-subagent-cache-ttl-and-compaction-window.md) | One-hour subagent cache and a 250k-token compaction window | accepted | 2026-10-12 |
| [0006](0006-warn-only-subagent-brief-hook.md) | A warn-only hook for subagent briefs | accepted | 2026-10-12 |
| [0007](0007-core-guides-imported-add-ons-on-demand.md) | Core guides imported, add-on guides read on demand | accepted | 2026-10-14 |
| [0008](0008-preventive-rules-with-a-why-line.md) | Preventive rules carry a Why line until they earn a cost | accepted | 2026-10-14 |
| [0009](0009-warn-only-bash-command-hook.md) | A warn-only hook for shell commands that break core rules | accepted | 2026-10-15 |
| [0010](0010-pack-gates-ci-live-sync-and-backup-pruning.md) | Pack gates in one script, CI, a live-sync script and opt-in backup pruning | accepted | 2026-10-15 |
| [0011](0011-official-plugins-by-name-and-security-audit-skill.md) | Official plugins by name, and the security-audit skill through a pinned skills CLI | accepted | 2026-10-16 |
| [0012](0012-usage-log-hook.md) | A usage-log hook for context housekeeping | accepted | 2026-11-09 |
| [0013](0013-lsp-server-check-hook.md) | Install LSP servers with their plugins, and check them at session start | accepted | 2026-11-16 |
| [0014](0014-launcher-keeps-one-claude-code.md) | The launcher keeps one Claude Code, the native one, first on PATH | accepted | 2026-11-10 |
| [0015](0015-agents-blocked-near-usage-limits.md) | The statusline saves the usage limits, and new agents are blocked near them | accepted | 2026-11-16 |
| [0016](0016-lsp-core-rule-and-symbol-search-hook.md) | A core LSP rule, and a warn-only hook for text searches on code symbols | accepted | 2026-11-17 |
| [0017](0017-lsp-guide-is-a-core-guide.md) | The LSP guide is a core guide, loaded in every session | accepted | 2026-11-24 |
| [0018](0018-lsp-setup-per-project-language.md) | LSP plugins and servers follow the languages a project uses | accepted | 2026-11-24 |
| [0019](0019-ask-llm-text-tasks-to-other-models.md) | Plain text work goes to other models through ask-llm, never code | accepted | 2026-11-25 |
| [0020](0020-ask-llm-web-fallback-without-keys.md) | ask-llm falls back to the web pages when no API key is set | accepted | 2026-11-25 |
| [0021](0021-ollama-pick-live-local-model-choice.md) | ollama-pick chooses the local model from ollama.com's live list | accepted | 2026-11-25 |
| [0022](0022-memsearch-runs-from-the-project-root.md) | memsearch runs from the project root; strays are warned about and listed, never deleted | accepted | 2026-12-04 |
| [0023](0023-downloads-blocked-on-hotspot-networks.md) | Downloads are blocked on a hotspot or unknown network until the user says yes | accepted | 2026-12-11 |
| [0024](0024-rarely-used-plugins-installed-off.md) | Rarely used plugins are installed but left off | accepted | 2026-12-11 |
| [0025](0025-prompt-hook-offers-off-plugins.md) | A prompt hook offers off plugins and points to on ones | accepted | 2026-12-11 |
| [0026](0026-windows-git-bash-and-claude-only-text.md) | Git Bash installs on Windows, and plain text kept inside Claude | accepted | 2026-12-14 |
| [0027](0027-branches-by-model-version.md) | One branch per model generation | accepted | 2026-12-26 |
| [0028](0028-working-scripts-saved-at-once.md) | Working scripts are saved at once | accepted | 2026-12-26 |
| [0029](0029-affected-tests-while-working.md) | Affected tests while working, the full suite at set points | accepted | 2026-12-27 |
| [0030](0030-docs-and-subagent-rules-on-demand.md) | Docs and subagent rules load on demand | accepted | 2026-12-27 |
| [0031](0031-rules-follow-the-model.md) | Rules and caveman level follow the session's model | accepted | 2026-12-27 |
