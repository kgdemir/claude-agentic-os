# Network and downloads

Applies before any download: container images, models, datasets, packages with a cold cache,
browser installs, a big `git clone`, any large file.

- **A download on a phone hotspot or an unknown network waits for the user.** The
  `check-bash-command.py` hook blocks a Bash download there. A hotspot is a metered, tethered or
  mobile line, or a Wi-Fi with a phone name (a bare `iPhone` counts); unknown is any network not
  in `~/.claude/main-networks.txt` once that file lists main lines, and a Wi-Fi named like a
  mobile router (`5G`, `LTE`) until it is listed. The block message says what
  to do, including the command that marks an unmarked hotspot as metered on this OS; run that
  only on the user's yes.
  *Cost: an Open WebUI image pull and its retry loop used about 2.5 GB of a 15 GB hotspot plan
  while the main line was down; nobody asked first.*
- **Under 10 MB in total goes ahead without asking.** Estimate the whole command: every
  package, image layer and file. Put `DOWNLOAD_MB=<estimate>` in front of the command and the
  hook lets it through. A size not known counts as 10 MB or more.
  *Why: a small package or one page costs less than the question about it.*
- **10 MB or more: ask through `AskUserQuestion` first**, naming what, the rough size, why, and
  a way without the download. On yes, run it again with `DOWNLOAD_APPROVED=1` in front. On an
  unknown network, also offer "yes, and remember this network as a main line", which runs
  `python3 ~/.claude/hooks/check-bash-command.py --add-network`; never on a hotspot. Downloads
  the user asked for by name (a web search, one page) need no question.
  *Why: the user knows the data plan and the network; a remembered main line stops the same
  question on every download at home or at work.*
- **The hook sees only Bash download commands.** Before any other download (a script that
  fetches a model, a tool other than Bash), run
  `python3 ~/.claude/hooks/check-bash-command.py --network`: `main` or `open` goes ahead;
  `hotspot` or `unknown` follows the two rules above.
  *Why: a program that downloads inside its own code looks like any other command to the hook.*
- **A failed download is diagnosed, never retried in a loop**, on any network: read the error,
  check the network, then report or ask.
  *Cost: the same pull was retried in a loop on that hotspot, and the error was never read.*
