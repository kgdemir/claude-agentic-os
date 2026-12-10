# ADR-0023: Downloads are blocked on a hotspot or unknown network until the user says yes

**Date**: 2026-12-11
**Status**: accepted
**Deciders**: Kerim Gökhan DEMİR

## Context

An Open WebUI image pull and its retry loop used about 2.5 GB of a 15 GB phone
hotspot plan while the main line was down. Nobody asked before the pull, and
the failure was retried instead of read. A rule in `CLAUDE.md` alone did not
stop it: the model has to remember to check the network before every download.

The rule was first written for one person: their Wi-Fi names and their phone's
hotspot name. The pack needs it for anyone. Phone hotspots are often named
only `iPhone` or `Iphone`, so a name list must match without case.

The other checks in `check-bash-command.py` warn and let the command run
(ADR-0009). A warning about a download arrives after the data is spent.

Implemented in commit `2d10235`.

## Decision

- A core guide, `guides/core/network-downloads.md`, imported in every session,
  holds the rule. It names no person or network.
- `check-bash-command.py` **blocks** a download command (image pull, package
  install, clone, file fetch, a fetch piped into a shell) when the network is:
  - a **hotspot**: metered in NetworkManager, a mobile modem, USB or Bluetooth
    tethering, or a Wi-Fi with a phone or mobile-router name, matched without
    case;
  - **unknown**: when `~/.claude/main-networks.txt` lists main lines, any
    network not on it, or one `nmcli` cannot read.
  With no main lines listed, only a hotspot blocks. The network is read only
  when the command downloads, so other commands cost nothing extra.
- A command goes through with `DOWNLOAD_MB=<estimate>` under 10 MB
  (`SMALL_DOWNLOAD_MB`), or with `DOWNLOAD_APPROVED=1` after the user said yes
  through `AskUserQuestion`. A size not known counts as 10 MB or more.
- On an unknown network the question also offers to remember it; on that
  answer, `check-bash-command.py --add-network` appends the network in use to
  `main-networks.txt`. `--network` prints the verdict, for downloads the hook
  cannot see.
- iPhone hotspots send no metered flag. When a hotspot is caught by its name
  only, the block message offers to mark it metered, and `--metered-command`
  prints the command or setting for the OS in use: `nmcli` on Linux, Low Data
  Mode in System Settings on macOS (no command exists), `netsh wlan set
  profileparameter ... cost=Fixed` on Windows and WSL. It runs only on the
  user's yes.
- `install.sh` asks for the main lines where `nmcli` exists (`--main-networks`
  sets them); `tools/check-values.sh` checks that the guide quotes the hook's
  limit.

## Alternatives Considered

### Alternative 1: Rule only, no hook
- **Pros**: no new code; works on every OS.
- **Cons**: depends on the model remembering, which is how the 2.5 GB was lost.
- **Why not**: the incident happened with the rule in place in spirit.

### Alternative 2: Warn-only, like the other checks
- **Pros**: keeps the hook's one behaviour (ADR-0009).
- **Cons**: the command runs before the warning is read.
- **Why not**: the data is spent by then.

### Alternative 3: Hook asks through Claude Code's permission prompt
- **Pros**: one prompt, no marker words in commands.
- **Cons**: the prompt cannot carry the size, the reason or a way without the
  download, and cannot offer to remember the network.
- **Why not**: the owner chose a block followed by Claude's own question.

### Alternative 4: The hook measures the download size
- **Pros**: no estimate needed from the model.
- **Cons**: an image pull, a package install or an install script does not say
  its size before it starts; asking a registry costs data and time per call.
- **Why not**: the model estimates and writes the estimate in the command,
  where the user can see it.

## Consequences

### Positive
- No download of 10 MB or more runs on a hotspot without a yes.
- The estimate and the approval show in the command line itself.
- A main line is remembered once, from the question, without editing files.

### Negative
- `check-bash-command.py` is no longer warn-only; ADR-0009 is amended.
- On a hotspot, `docker run` of an image already present is blocked too; the
  model can pass `DOWNLOAD_MB=0`.
- Network reading needs `nmcli`; elsewhere only the main-line list rule applies.

### Risks
- A model can underestimate on purpose or by mistake; the estimate is visible
  in the transcript.
- A home router named with `5G` counts as a hotspot until it is listed as a
  main line.
- A download command not in the hook's list runs unchecked; the guide sends the
  model to `--network` first.

## Amendment 2026-12-11

A review found misses and false blocks, fixed in the hook:

- Launchers and their options are skipped (`sudo -E`, `env -i`,
  `timeout 600`, `nohup`, `nice -n`, `xargs -n`), and so are options that take
  a value before the matched words (`docker compose -f x.yml up`,
  `npm --prefix web install`). `bash -c '...'` is read inside.
  `claude plugin install` and `update`, and `claude plugin marketplace add`
  and `update`, are downloads.
- curl saves only with `-O`, or `-o` to a file: in a bundle such as `-XPOST`
  the letters after a value-taking option are its value, and `-o /dev/null`
  or `-o -` keeps nothing.
- Only phone names make a hotspot. A name home routers also carry
  (`huawei`, `xiaomi`, `4G`, `5G`, `LTE`; `2.4G` is a Wi-Fi band) makes the
  network unknown, even with no main lines listed, so remembering it is
  offered. This replaces the risk "a home router named with `5G` counts as a
  hotspot".
- With no `nmcli` installed the network can never be read, so the verdict is
  `open`, not `unknown`; before, a listed main line blocked every download
  there.
- `--add-network` refuses a hotspot, so the rule "never remember a hotspot"
  no longer depends on the guide alone.
