# LSP servers: checking and installing

Applies when a language server is missing: the `check-lsp-servers.py` hook warned at session
start, an `LSP` lookup returned nothing, or a server or LSP plugin is being installed. Using the
`LSP` tool is in `~/.claude/guides/core/lsp.md`.

- **Check that a server can start before the first lookup.** A plugin alone is not enough: it
  only names a server program (the `command` in its `lspServers`), which must be on `PATH`
  (`command -v <command>`). The `check-lsp-servers.py` hook warns at session start when one is
  missing. The plugins in `claude-plugins-official`:
  `clangd-lsp`, `csharp-lsp`, `gopls-lsp`, `jdtls-lsp`, `kotlin-lsp`, `lua-lsp`, `php-lsp`,
  `pyright-lsp`, `ruby-lsp`, `rust-analyzer-lsp`, `swift-lsp`, `typescript-lsp`; each one's
  README gives the install command for its server. Look these up yourself; never tell the user
  "I have not checked whether a plugin exists".
  *Cost: in a C# and TypeScript project, `typescript-lsp` was on but `typescript-language-server`
  was not installed, and no C# plugin was installed although `csharp-lsp` exists. The `LSP` tool
  was never used, and every lookup in the session, the agents' too, fell back to grep unnoticed.*
- **TypeScript 7 has no language server yet; keep TypeScript 6 beside the server.**
  `typescript-language-server` drives TypeScript's `tsserver`, which TypeScript 7 (the native
  port) does not ship. It uses the project's `node_modules/typescript` when that has a `tsserver`,
  else the TypeScript installed next to it. So install the server in its own folder with
  `typescript@6` (`npm install --prefix ~/.local/share/ts-lsp typescript-language-server@6
  typescript@6`, linked into `~/.local/bin`), never with a global `npm install -g typescript`,
  and leave the project and the global `tsc` on 7. Definitions, references and callers come out
  the same. Move to TypeScript 7's own server once it ships one.
  *Cost: a global `npm install -g typescript-language-server typescript` pulled TypeScript 7, and
  the server failed with "Could not find a valid TypeScript installation".*
- **csharp-ls 0.29.0 and later need the .NET 11 SDK; below it, pin the last .NET 10 build.**
  Those versions ship only a .NET 11 build, which a .NET 10 SDK refuses with "Settings file
  'DotnetToolSettings.xml' was not found in the package". Check `dotnet --version` first: below
  11, install `dotnet tool install --global csharp-ls --version 0.28.0`; on 11 or later, leave out
  `--version`. The tool goes into `~/.dotnet/tools` with no admin rights, and that folder must be
  on `PATH`.
  *Cost: on a .NET 10 machine csharp-ls 0.29.0 and 0.30.0 failed to install, and C# had no server
  until an older version was pinned by hand.*
- **When a plugin or its server is missing,** say so at once and offer both installs through
  `AskUserQuestion`, with the exact commands (`claude plugin install <plugin>@claude-plugins-official`
  and the README's server command). Language servers are loaded when a session starts, so a new
  session is needed after installing. Until then, use grep and say the results are text matches,
  not resolved references.
  *Why: a silent fallback to grep reads as a complete reference list when it is not.*
