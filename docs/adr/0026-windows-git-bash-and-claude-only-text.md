# ADR-0026: Git Bash installs on Windows, and plain text kept inside Claude

**Date**: 2026-12-14
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

The pack was set up by hand on a corporate Windows 11 PC with no admin rights,
under Git Bash. `install.sh` sees `MINGW64_NT-...` as an unknown system
(`OS_KIND=other`): it writes the guides but skips the statusline and the
launcher, and registers hooks as `python3 /c/Users/...`, a form that was not
tried there. On that PC files, hooks and settings were copied and merged by
hand. The hooks worked when registered as
`python "C:/Users/<user>/.claude/hooks/<name>.py"`.

Three more findings came out of that install:

- The download guard (ADR-0023) read the network only with `nmcli`, which
  Windows lacks, so it always said "open".
- csharp-ls 0.29.0 and 0.30.0 failed to install. They ship only a
  `tools/net11.0` build, which a .NET 10 SDK refuses; the same failure
  reproduces on Linux, so it is a .NET version problem, not a Windows one.
- Python before 3.15 on Windows reads piped input and files in the ANSI code
  page. On Turkish Windows (cp1254) the UTF-8 bytes of `Ş` and `Ğ` cannot be
  decoded, so a hook given such a prompt fails to parse it and exits 0 without
  its check, and the installer's own Python can misread `settings.json`.

The owner also keeps a guide on that PC that sends plain text work only to
Haiku subagents, never to another provider. The pack offered only `ask-llm`
(ADR-0019), which hands text to Gemini, OpenRouter, OpenAI, a local model or a
chat page.

Implemented in commits `d89b41d` (netsh), `3feb614` (text kept inside Claude) and
`151cd63` (Git Bash installer).

## Decision

- `install.sh` treats `MINGW*` and `MSYS*` as `OS_KIND=windows`. There it turns
  `DEST` and the projects folder into `C:/` paths with `cygpath -m`, runs its
  own Python as `python` with `PYTHONUTF8=1` (`python3` is often the Microsoft
  Store alias there), registers each hook as
  `python -X utf8 "C:/.../hooks/<name>.py"` (the tested form plus UTF-8 mode)
  and the statusline as `bash "C:/.../statusline.sh"`. A hook command whose last
  word is the same script, as one set up by hand, is replaced rather than kept
  beside it. It skips the launcher, `ask-llm` and `lsp-setup` with a note that
  points to the README's Windows section. macOS and Linux output is unchanged.
- `check-bash-command.py` on Windows reads the Wi-Fi in use with
  `netsh wlan show interfaces`, and its profile's cost with
  `netsh wlan show profiles name=<SSID>`. A `Fixed` or `Variable` cost counts
  as metered. netsh is started from Python by its full path in `System32`, with
  no PowerShell or `cmd` start-up; a bare name would be looked up in the
  project folder first. A stopped Wi-Fi service (`wlansvc`) or no Wi-Fi in use
  counts as "open", as a missing nmcli does on Linux; any other netsh failure
  counts as "unknown" once main lines are listed. A failed profile lookup
  leaves the cost unread, and the phone-name rules still run. The phone-name
  rules and `main-networks.txt` apply as on Linux. The installer asks for main
  lines on Windows too.
- `lsp-setup` pins csharp-ls `CSHARP_LS_NET10_VERSION` (0.28.0) when
  `dotnet --version` is below 11 or cannot be read (ADR-0018 amendment).
- A new option, `--no-other-models`, fills the plain-text trigger row's
  `{{TEXT_TASKS_GUIDE}}` with `addons/text-tasks-in-claude.md` instead of
  `tools/ask-llm.md`. That guide keeps text with Haiku subagents and forbids
  other providers. The installer then skips `llm` and the local model step.
  It is asked at a terminal; `-y` keeps the choice an earlier install left in
  `CLAUDE.md`, else `ask-llm`. Without the launcher, which brings `ask-llm`,
  the row always names the add-on, so it never points to a missing program.
- The README gains a section that lists what was tested on Windows, what
  needs a manual step, what failed and what was never tried. Every change
  above is listed there as untested on Windows.

## Alternatives Considered

### Alternative 1: Document the manual steps only
- **Pros**: no installer code that has never run on Windows.
- **Cons**: every Windows install repeats the hand merge, with the same
  mistakes (relative or `/c/` paths, `python3`).
- **Why not**: the tested hook form is known; writing it is cheaper than
  describing it, and Linux output is shown unchanged.

### Alternative 2: Read the network through PowerShell
- **Pros**: the WinRT connection-cost API reports the cost of the line in
  use, wired too, without parsing translated text.
- **Cons**: PowerShell takes about a second to start, on every Bash call that
  downloads; each network call in the hook has a 3-second limit.
- **Why not**: the owner asked for a way without PowerShell overhead; netsh
  is a plain program and covers the hotspot case, which is Wi-Fi.

### Alternative 3: Always pin csharp-ls
- **Pros**: one command on every machine.
- **Cons**: a .NET 11 SDK would stay on an old server forever.
- **Why not**: the SDK version is one quick call away.

### Alternative 4: Swap the trigger row with sed, no placeholder
- **Pros**: the template keeps a real path.
- **Cons**: a second way of filling the template, outside the placeholder
  contract (ADR-0001).
- **Why not**: placeholders are how per-person choices reach the template;
  `tools/check-guides.sh` renders the default to check the row.

## Consequences

### Positive
- A Git Bash install writes the hook and statusline forms that were tested by
  hand, and a Turkish prompt no longer turns the hooks off silently.
- The download guard has a chance to work on Windows Wi-Fi.
- A .NET 10 machine gets a csharp-ls that installs.
- People who want no text to leave Anthropic can say so at install.

### Negative
- The Windows installer path, `-X utf8` and the netsh check ran only in
  simulations on Linux (fake `uname` and `cygpath`, stub `netsh`).
- On Windows only Wi-Fi is read: a wired line or USB tethering counts as
  "open", and the cost is read only from English netsh output.
- `CSHARP_LS_NET10_VERSION` must be raised by hand if a later .NET 10 build
  ships.

### Risks
- Newer Windows 11 builds need location access before netsh shows Wi-Fi
  details; without it the check reads "unknown" with main lines listed, so
  downloads ask first, and "open" without them.
- A Wi-Fi profile named apart from its SSID, or a name the console code page
  garbles, leaves its cost unread; only the name rules and the main list apply.
- The `wlansvc` match assumes netsh keeps the service name in translated
  messages.
- If Claude Code on Windows runs hook commands outside Git Bash, `bash` in the
  statusline command may resolve to WSL's `bash.exe`.
