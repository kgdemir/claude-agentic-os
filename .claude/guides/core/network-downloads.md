# Network and downloads

Applies before any download: container images (`docker pull`, and `docker run` / `compose up`
of an image not present locally), models, datasets, packages with a cold cache (`uv sync`,
`pip`, `npm install`, `apt`), browser installs, a `git clone` of a big repo, any large file.

- **A download on a phone hotspot or an unknown network waits for the user.** The
  `check-bash-command.py` hook blocks a download command before it runs when the network is:
  - a **hotspot**: metered in NetworkManager (`yes` or `yes (guessed)`: Android hotspots send a
    DHCP `ANDROID_METERED` flag, iPhone hotspots send none), a mobile modem, USB or Bluetooth tethering, or a Wi-Fi with a phone
    or mobile-router name, matched without case: a bare `Iphone` or `iPhone` counts, as do
    `<name>'s iPhone`, `AndroidAP`, `Galaxy`, `Redmi`, `MiFi`, `Superbox`, `4G`, `5G`, `LTE`;
  - **unknown**: when `~/.claude/main-networks.txt` lists main lines (one Wi-Fi or connection
    name per line), any network not on it, wired included, or one `nmcli` cannot read.

  A hotspot that is not marked metered (an iPhone, as a rule) can be marked once, so the
  system treats it as metered too: `python3 ~/.claude/hooks/check-bash-command.py
  --metered-command` prints the command or setting for this OS (Linux, macOS, Windows, WSL)
  and the Wi-Fi in use. Offer it through `AskUserQuestion`; run it only on yes.
  With no main lines listed, only a hotspot blocks. Reading the network needs `nmcli`
  (NetworkManager); without it, downloads go ahead when no main lines are listed, and wait
  when some are.
  *Cost: an Open WebUI image pull and its retry loop used about 2.5 GB of a 15 GB hotspot plan
  while the main line was down; nobody asked first.*
- **Under 10 MB in total goes ahead without asking.** Estimate the whole command: every
  package, image layer and file. Put `DOWNLOAD_MB=<estimate>` in front of the command and the
  hook lets it through. A size not known counts as 10 MB or more.
  *Why: a small package or one page costs less than the question about it.*
- **10 MB or more: ask through `AskUserQuestion` first**, naming what, the rough size, why, and
  a way without the download. On yes, run it again with `DOWNLOAD_APPROVED=1` in front. On an
  unknown network, also offer "yes, and remember this network as a main line"; on that answer,
  run `python3 ~/.claude/hooks/check-bash-command.py --add-network`, which appends the network
  in use to `main-networks.txt`. Never offer it on a hotspot, and never add a network the user
  did not choose. Downloads the user asked for by name (a web search, one page) need no question.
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
