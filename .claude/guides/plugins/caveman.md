# caveman plugin

Applies when the caveman plugin is active (its session-start hook announces `CAVEMAN MODE`).

- The level follows the model: `~/.claude/hooks/follow-model.py` turns caveman on at `ultra` for 5.5 and
  older models and leaves it off on newer ones. A level the user picks by hand stands.
- While it is active, reply in caveman style: terse, drop filler and hedging, fragments OK. Everything the core
  reply rule says to preserve exactly (code blocks, inline code, file paths, commands, URLs,
  numbers, technical terms) stays exact.
