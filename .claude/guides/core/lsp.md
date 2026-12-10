# LSP (code navigation)

Applies when a task needs to find where code is defined, used or called: functions, methods,
classes, interfaces, variables, types.

- **Use the `LSP` tool for code symbols, not grep.** Definition: `goToDefinition`. Every use:
  `findReferences`. Callers and callees: `incomingCalls`, `outgoingCalls` (after
  `prepareCallHierarchy`). Implementations of an interface or abstract method:
  `goToImplementation`. Type and docs: `hover`. Outline of one file: `documentSymbol`.
  *Why: grep matches text, so it also hits comments, strings and the same name in other scopes,
  and it misses aliased imports, overloads and calls through an interface.*
- **Find the position first.** Every operation takes a file, line and character. Start from
  `workspaceSymbol` with the name (never an empty query), or `documentSymbol` on the file, then
  pass the position it returns.
  *Why: a position off by one lands on whitespace or a keyword, and the server returns nothing.*
- **Before a rename, delete or signature change, list every caller** with `findReferences` or
  `incomingCalls`, and change them in the same step.
  *Why: a caller missed by a text search breaks the build in a module that was never opened.*
- **grep stays right for text that is not a code symbol:** docs, config keys, log lines, error
  messages, string literals, file names, and languages with no language server.
  *Why: a language server only knows symbols; for plain text, grep is the faster and complete tool.*
- **A missing server is said out loud.** When a lookup returns nothing or the
  `check-lsp-servers.py` hook warns at session start, say so, use grep, and call its results
  text matches, not resolved references. Installing servers: `~/.claude/guides/tools/lsp-servers.md`.
  *Why: a silent fallback to grep reads as a complete reference list when it is not.*
- **Subagent briefs say it too.** When an agent will look up code symbols, its brief says to use
  the `LSP` tool, or that no server is running and its grep results are text matches.
  *Why: an agent does not see this guide unless told, and defaults to grep.*
- **Offer a better tool when one fits.** When the question is better answered by something else,
  name it and offer it instead of forcing LSP or grep: the compiler or type checker for every
  error in the project, a test run for what the code does at runtime.
  *Why: navigation answers "where", not "does it work"; using it for the second gives a
  confident wrong answer.*
