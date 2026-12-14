# Simple text tasks inside Claude

Optional add-on, chosen at install with `--no-other-models` in place of
`~/.claude/guides/tools/ask-llm.md`. Applies when a task is plain text work that needs no
judgment about the code: drafts, rewording, translation, summaries of a given text, many
similar short texts. Claude decides on its own when a task fits; it does not wait to be asked.

- **No other model sees the text.** Never send it to Gemini, OpenRouter, OpenAI, a local model
  (Ollama or any other) or a chat web page, not through `ask-llm`, `llm`, a script or a
  browser, even when one of them is installed. Only when {{CALL_NAME}} names such a model for
  one task, use it for that task alone.
  *Why: this install was set up so that only Anthropic receives the text; work and personal
  data sent elsewhere falls under another provider's terms and retention.*
- **Use a Haiku subagent for simple text work.** Start the `Agent` tool with
  `model: "haiku"` and a short brief (`Goal:`, `Files:`, `Done:`) instead of writing it in the
  main model. A sentence or two is quicker to write in place.
  *Why: the main model is the costliest way to do simple work, and a Haiku subagent uses much
  less of the plan limits without any data leaving Anthropic.*
- **Check what comes back before using it.** Read at least a sample: language, format,
  nothing cut off, nothing invented.
  *Why: a smaller model fails quietly, and text handed back as Claude's own work is trusted as
  if Claude had checked it.*
