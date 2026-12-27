# Subagents

Applies before starting, briefing or messaging a subagent. Reviews and background jobs are core:
`~/.claude/guides/core/agent-working-rules.md` §3.

- **Know the subagent cache TTL before you wait on one.** Subagent prompt caches live 5 minutes by default. `install.sh` sets `subagentPromptCacheTtl` to `1h`, but `1h` is silently ignored while a Claude subscription is in overage. Without that setting, or when in doubt, assume 5 minutes. Once a subagent is idle past its TTL, its next request pays for its whole history again.
  *Why: a wrong guess about the cache re-pays an agent's whole history at full price.*
- **A subagent never waits past its TTL in one command:** at most 4 minutes on a 5-minute cache, 55 minutes on a 1-hour cache. Poll in short chunks (`until <check>; do sleep 30; done` with a bounded loop count, or repeated short checks) instead of one long `sleep` or one long blocking call.
  *Why: one long blocking call outlives the cache, and the next request pays for everything again.*
- **Brief a subagent so it can finish without asking back.** Every brief has a `Goal:` line (one sentence), a `Files:` line (the files or paths involved, plus what is already known or ruled out) and a `Done:` line (the output wanted and how it is checked). If something is unclear, the agent picks the safest reading, says which one in its result, and does not stop to ask. A subagent waiting on a question sits idle while its cache expires. The `check-agent-brief.py` hook reminds you when a brief lacks one of the three lines (warn-only, never blocks); `Explore`, `claude-code-guide`, `statusline-setup` and forks are exempt.
  *Why: a fresh agent sees only its brief; what is missing there comes back as a question or a wrong guess.*
- **The main session manages; agents carry out orders.** Write the brief as orders: "Do X. Commit after Y. Stop at Z and report." Never "consider", "you may", "if useful". Put every limit in the first brief: time and usage budget, stop points, commit points, what not to touch. The agent carries them out and reports; it does not widen or renegotiate the scope, and rulings come from the main session. A correction is also a short, exact order.
  *Cost: a note sent to a running implementer seemed ignored; a message reaches an agent only at its next tool call, and the agent hit the usage limit first, its work half done.*
- **Agents stay inside the 5-hour and weekly limits.** A subagent spends the same plan limit as the main session, and one that hits it stops mid-task. The model cannot see the limits; the statusline saves them to `~/.claude/usage/limits.json`, and `check-agent-brief.py` adds both numbers to the context when one is high and blocks new agents near the limit (ADR-0015). When usage is high, give agents small tasks with an early stop point, order a running one to stop at its next checkpoint and report, or do the work in the main session.
  *Why: an agent stopped by the limit leaves its work half done.*
- **Never message a subagent that has been idle past its TTL.** Its cache is gone, so waking it re-sends its whole history at full price — more than a new agent costs. Start a fresh one with a short brief: the goal, the files involved, what is already done. Within the TTL, messaging it is the cheaper option.
  *Why: waking it costs more than starting a new one with a short brief.*
