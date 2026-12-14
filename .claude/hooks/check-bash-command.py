#!/usr/bin/env python3
"""PreToolUse hook for the Bash tool: remind the model when a shell command
breaks one of the rules that a command line can show.

Checks (each names its rule: § is guides/core/agent-working-rules.md):
- git safety (§6, §9): `git add -A` / `git add .`, `git push --force` without
  `--force-with-lease`, `git reset --hard`, `git clean -f`.
- AI attribution (global CLAUDE.md): a commit, tag, PR, issue or release text
  carrying a `Co-Authored-By:` trailer or a "Generated with Claude" line.
- gate pipes (§1): a build, test or lint command piped into another command
  without `set -o pipefail`, so `$?` belongs to the last command.
- secrets (§9): on `git commit`, added lines in the staged diff that look like
  keys, tokens, private keys or passwords. Only the file and the kind of
  secret are reported, never the value.
- memsearch folder (guides/plugins/memsearch.md): `memsearch` run in a
  subfolder of the project whose root holds the index; the relative
  `milvus.uri` makes a new, empty index in the folder it runs from.
- download network (guides/core/network-downloads.md): a command that
  downloads (image pull, package install, clone, file fetch) while the
  network is a phone hotspot, or one not in main-networks.txt when that list
  is set. This check BLOCKS the command, because a warning arrives after the
  data is spent. It goes through with `DOWNLOAD_MB=<n>` under
  SMALL_DOWNLOAD_MB, or with `DOWNLOAD_APPROVED=1` after the user said yes.

The other checks are warn-only: the command always runs. Any unexpected
input is let through silently, so the hook can never break a session.

`check-bash-command.py --network` prints the network verdict, for a download
the hook cannot see. `--add-network` appends the networks in use to
main-networks.txt, once the user chose to remember them as main lines.
`--metered-command` prints how to mark the Wi-Fi in use as metered on this OS
(Linux, macOS, Windows, WSL), for the user to approve.
"""
import json
import os
import platform
import re
import shlex
import subprocess
import sys

GIT_TIMEOUT_SECONDS = 5
MESSAGE_FILE_MAX_BYTES = 64 * 1024

# Splits a command line into the simple commands joined by && || ; | or newline.
SEGMENT_SPLIT = re.compile(r"&&|\|\||;|\n|(?<!\|)\|(?!\|)")
PIPE_SPLIT = re.compile(r"(?<!\|)\|(?!\|)")
CHAIN_SPLIT = re.compile(r"&&|\|\||;|\n")

# git options that take a value and come before the subcommand.
GIT_OPTIONS_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}

ATTRIBUTION = re.compile(
    r"co-authored-by:|generated with \[?claude|noreply@anthropic\.com", re.IGNORECASE
)
# Only used when the command line cannot be tokenised (unbalanced quotes).
TEXT_COMMANDS = re.compile(r"\bgit\s+(commit|tag|notes)\b|\bgh\s+(pr|issue|release)\b")
GIT_TEXT_SUBCOMMANDS = {"commit", "tag", "notes"}
GH_TEXT_SUBCOMMANDS = {"pr", "issue", "release"}
# Options naming a file that holds the message, body or notes (`-` means stdin).
MESSAGE_FILE_OPTIONS = {"-F", "--file", "--body-file", "--notes-file"}
# Short options that take a value, so a bundle stops there (`-mF` is message "F").
SHORT_OPTIONS_WITH_VALUE = set("mCct")
# A backslash at the end of a line continues the command on the next one.
LINE_CONTINUATION = re.compile(r"\\\r?\n")
COMMAND_WRAPPERS = {"sudo", "command", "time", "env", "exec"}
# Escapes inside bash `$'...'` that the checks need decoded; any other `\x` is x.
ANSI_C_ESCAPES = {"n": "\n", "t": "\t", "r": "\r"}
# Commands whose output file holds the text of the files they read.
COPY_COMMANDS = {"cat", "cp"}
# memsearch's index under a project root, the calls that never open it (no
# --milvus-uri option), and the launchers it can run through.
MEMSEARCH_INDEX = os.path.join(".memsearch", "milvus.db")
MEMSEARCH_NO_INDEX = {"config", "skills", "summarize", "transcript", "--help", "--version"}
MEMSEARCH_LAUNCHERS = {"uvx", "timeout", "nice", "nohup"}
CD_OPTIONS = {"-L", "-P", "-e", "-@", "--"}

# Download network check. Under SMALL_DOWNLOAD_MB a download needs no question.
SMALL_DOWNLOAD_MB = 10
DOWNLOAD_APPROVED = "DOWNLOAD_APPROVED=1"
DOWNLOAD_SIZE = re.compile(r"^DOWNLOAD_MB=(\d+(?:\.\d+)?)$")
NETWORK_TIMEOUT_SECONDS = 3
MAIN_NETWORKS_FILE = "main-networks.txt"
NETWORK_FLAG = "--network"
ADD_NETWORK_FLAG = "--add-network"
METERED_COMMAND_FLAG = "--metered-command"
# platform.system() names for Windows, also under Cygwin, MSYS and MinGW shells.
WINDOWS_SYSTEMS = ("Windows", "CYGWIN", "MSYS", "MINGW")
# Windows has no nmcli. netsh, a plain program with no PowerShell start-up, names
# the Wi-Fi in use and the cost set on its profile; only Wi-Fi is read. Its labels
# are translated with the Windows language except SSID, so the cost is matched in
# English output only. Fixed and Variable are the metered costs. [ \t], not \s:
# an empty value must not run on into the next line.
WLAN_SSID = re.compile(r"^[ \t]*SSID[ \t]*:[ \t]*(.*?)[ \t]*$", re.MULTILINE)
WLAN_COST = re.compile(r"^[ \t]*Cost[ \t]*:[ \t]*(\w+)", re.MULTILINE)
METERED_COSTS = {"Fixed", "Variable"}
# netsh names the Wi-Fi service wlansvc when it is not running: no Wi-Fi to read,
# as on a wired desktop. Any other failure, such as no location permission,
# leaves the network unknown.
WLAN_SERVICE = "wlansvc"
# netsh writes in the console (OEM) code page, which Python names "oem" on Windows only.
NETSH_ENCODING = "oem" if sys.platform == "win32" else None
# netsh is started by its full path: Windows looks a bare name up in the working
# folder, the project, before System32.
DEFAULT_SYSTEM_ROOT = r"C:\Windows"
# nmcli device types that carry internet traffic; bridges, loopback, VPNs and
# container veths are left out.
UPLINK_TYPES = {"wifi", "ethernet", "gsm", "cdma", "bt"}
MOBILE_TYPES = {"gsm": "mobile broadband modem", "cdma": "mobile broadband modem", "bt": "Bluetooth tethering"}
TETHER_DRIVERS = {"rndis_host": "USB tethering (Android)", "ipheth": "USB tethering (iPhone)"}
# Wi-Fi names of phones and mobile routers, matched without case: an iPhone
# hotspot may be named just `Iphone`. Short words must stand alone, so
# `motorway` or `revivo` do not match.
HOTSPOT_NAME = re.compile(
    r"iphone|ipad|android|galaxy|redmi|pixel|oneplus|realme|mifi|jetpack|superbox"
    r"|ki[sş]iye ait|ki[sş]inin"
    r"|(?<![a-z0-9])(?:poco|oppo|vivo|moto)(?![a-z])",
    re.IGNORECASE,
)
# Names a phone or mobile router may have, but a home router too: the brands
# that make both, and a band or mobile word (`HUAWEI-5G-CPE`, but also
# `TurkTelekom_XXXX_5G`). Such a network is treated as unknown, not as a
# hotspot, so the user can remember it as a main line. `2.4G` is a Wi-Fi band.
MAYBE_MOBILE_NAME = re.compile(
    r"xiaomi|huawei|(?<![a-z0-9.])(?:4(?:\.5)?g|5g|lte)(?![a-z])",
    re.IGNORECASE,
)
# Commands that download, as the command word and the words after it (options
# skipped). A tuple with only the command word matches every call.
DOWNLOADS = {
    ("docker", "pull"), ("docker", "run"), ("docker", "create"), ("docker", "build"),
    ("docker", "compose", "up"), ("docker", "compose", "pull"), ("docker", "compose", "build"),
    ("docker-compose", "up"), ("docker-compose", "pull"), ("docker-compose", "build"),
    ("podman", "pull"), ("podman", "run"), ("podman", "build"),
    ("uv", "sync"), ("uv", "add"), ("uv", "pip", "install"), ("uv", "tool", "install"),
    ("uv", "python", "install"), ("uvx",), ("pip", "install"), ("pip3", "install"), ("pipx", "install"),
    ("poetry", "install"), ("poetry", "add"), ("conda", "install"), ("conda", "create"),
    ("mamba", "install"), ("mamba", "create"),
    ("npm", "install"), ("npm", "i"), ("npm", "ci"), ("npm", "update"), ("pnpm", "install"),
    ("pnpm", "i"), ("pnpm", "add"), ("yarn", "install"), ("yarn", "add"), ("bun", "install"),
    ("bun", "i"), ("bun", "add"), ("playwright", "install"), ("npx", "playwright", "install"),
    ("apt", "install"), ("apt", "upgrade"), ("apt", "full-upgrade"), ("apt-get", "install"),
    ("apt-get", "upgrade"), ("apt-get", "dist-upgrade"), ("dnf", "install"), ("dnf", "upgrade"),
    ("snap", "install"), ("snap", "refresh"), ("flatpak", "install"), ("brew", "install"), ("brew", "upgrade"),
    ("git", "clone"), ("git", "lfs", "pull"), ("git", "lfs", "fetch"), ("wget",),
    ("ollama", "pull"), ("ollama", "run"), ("huggingface-cli", "download"), ("hf", "download"),
    ("dotnet", "restore"), ("dotnet", "tool", "install"), ("dotnet", "workload", "install"),
    ("cargo", "install"), ("cargo", "fetch"), ("go", "install"), ("go", "mod", "download"),
    ("rustup", "update"), ("rustup", "toolchain", "install"),
    ("claude", "plugin", "install"), ("claude", "plugin", "update"),
    ("claude", "plugin", "marketplace", "add"), ("claude", "plugin", "marketplace", "update"),
}
# Options that take a value and may come before the words matched above
# (`docker compose -f x.yml up`, `npm --prefix web install`), per command word.
OPTIONS_WITH_VALUE = {
    "docker": {"-c", "--context", "-H", "--host", "--config", "-l", "--log-level", "-f", "--file",
               "-p", "--project-name", "--env-file", "--profile", "--project-directory"},
    "docker-compose": {"-f", "--file", "-p", "--project-name", "--env-file", "--profile", "--project-directory"},
    "podman": {"-c", "--connection", "--url", "--root", "--runroot"},
    "npm": {"--prefix", "-w", "--workspace"}, "pnpm": {"-C", "--dir", "-F", "--filter"},
    "yarn": {"--cwd"}, "bun": {"--cwd"}, "npx": {"-p", "--package"},
    "uv": {"--directory", "--project", "--cache-dir", "--config-file", "-p", "--python"},
    "poetry": {"-C", "--directory", "-P", "--project"},
    "pip": {"--proxy", "--cache-dir", "--log"}, "pip3": {"--proxy", "--cache-dir", "--log"},
    "apt": {"-o", "-c", "-t"}, "apt-get": {"-o", "-c", "-t"}, "dnf": {"-c", "--releasever", "--installroot"},
    "cargo": {"--config", "-Z", "-C"}, "go": {"-C"}, "dotnet": {"-d", "--diagnostics"},
}
# Words that run the command after them, with their options that take a value:
# `sudo -u x apt install`, `timeout -s KILL 600 docker pull` (timeout also
# takes a duration), `nohup`, `nice -n 5`, `xargs -n1 docker pull`.
LAUNCHERS = {
    "sudo": {"-u", "-g", "-h", "-p", "-C", "-D", "-r", "-t", "-U"}, "env": {"-u", "-C", "-S"},
    "timeout": {"-s", "-k", "--signal", "--kill-after"}, "nice": {"-n", "--adjustment"},
    "nohup": set(), "time": set(), "command": set(), "exec": set(), "stdbuf": {"-i", "-o", "-e"},
    "xargs": {"-n", "-I", "-L", "-P", "-d", "-E", "-s", "-a", "--max-args", "--replace",
              "--max-procs", "--delimiter", "--arg-file"},
}
DOWNLOAD_WORDS_MAX = max(len(pattern) for pattern in DOWNLOADS)
PYTHON_NAMES = re.compile(r"^python(\d+(\.\d+)?)?$")
FETCHERS = {"curl", "wget"}
SHELLS = {"sh", "bash", "zsh"}
CURL_REMOTE_NAME = {"--remote-name", "--remote-name-all", "--output-dir"}
CURL_OUTPUT = "--output"
# curl's one-letter options that take a value: in a bundle such as `-XPOST`
# the rest of the bundle is that value, so an `o` in it is not -o.
CURL_SHORT_WITH_VALUE = set("AbcCdDeEFHKmoPQrtTuUwxXyYz")
# Places that keep nothing: -o /dev/null (status checks) and -o - (stdout).
CURL_DISCARD = {"/dev/null", "-"}

# A gate is recognised only as the command a pipe stage runs, never as an
# argument (`grep x tools/check.sh | head` runs grep, not the gate).
GATE = re.compile(
    r"(?:(?:bash|sh)\s+|npx\s+|python3?\s+-m\s+)?"
    r"(?:(npm|pnpm|yarn|bun)\s+(run\s+)?(test|lint|build|typecheck)\b"
    r"|dotnet\s+(build|test|publish)\b"
    r"|(pytest|tsc|eslint|vitest|jest|ruff|mypy)\b"
    r"|(cargo|go)\s+(build|test)\b"
    r"|(\S*/)?tools/[\w.-]+\.sh\b)"
)
# A heredoc body is data, not commands: `|` and `git add .` inside it run nothing.
# Each body is cut out and its `<<EOF` replaced by a marker, so a check can
# still tell which command the body feeds.
HEREDOC = re.compile(r"<<-?[ \t]*(['\"]?)(\w+)\1([^\n]*\n)(.*?\n)?[ \t]*\2[ \t]*(?=\n|$)", re.DOTALL)
HEREDOC_MARKER = "__HEREDOC_{}__"
HEREDOC_MARKER_FIND = re.compile(r"__HEREDOC_(\d+)__")

# Leading `VAR=value` assignments and wrappers before the command word.
COMMAND_PREFIX = re.compile(r"^\s*(?:(?:\w+=\S*|sudo|time|env|command|exec)\s+)*")

SECRETS = (
    ("private key", re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")),
    ("AWS access key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("GitHub token", re.compile(r"\b(gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{22,})")),
    ("Slack token", re.compile(r"\bxox[abprs]-[A-Za-z0-9-]{10,}")),
    ("Anthropic or OpenAI key", re.compile(r"\bsk-(ant-|proj-)?[A-Za-z0-9_-]{32,}")),
    ("Google API key", re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b")),
    ("password in a connection string",
     re.compile(r"\b(password|pwd)\s*=\s*[^;'\"\s<>{}$%]{4,}", re.IGNORECASE)),
    ("secret value in JSON/YAML",
     re.compile(r"[\"']?(password|secret|api_?key|access_?token)[\"']?\s*[:=]\s*[\"'][^\"'<>{}$%]{6,}[\"']",
                re.IGNORECASE)),
)


def tokens(segment: str) -> list:
    try:
        return shlex.split(segment, comments=False)
    except ValueError:
        return segment.split()


def split_heredocs(command: str):
    """Return the command with heredoc bodies replaced by markers, and the bodies."""
    bodies = []

    def cut(match):
        bodies.append(match.group(4) or "")
        return HEREDOC_MARKER.format(len(bodies) - 1) + match.group(3)

    return HEREDOC.sub(cut, command), bodies


def ansi_c_quotes(code: str) -> str:
    """Rewrite each bash `$'...'` word as a plain single-quoted one, which shlex
    reads; left as is, its `\'` looks like unbalanced quotes."""
    out, i, quote = [], 0, None
    while i < len(code):
        ch = code[i]
        if quote:
            out.append(ch)
            if ch == "\\" and quote == '"' and i + 1 < len(code):
                out.append(code[i + 1])
                i += 1
            elif ch == quote:
                quote = None
        elif ch == "\\" and i + 1 < len(code):
            out.append(code[i:i + 2])
            i += 1
        elif code.startswith("$'", i):
            text, i = [], i + 2
            while i < len(code) and code[i] != "'":
                if code[i] == "\\" and i + 1 < len(code):
                    i += 1
                    text.append(ANSI_C_ESCAPES.get(code[i], code[i]))
                else:
                    text.append(code[i])
                i += 1
            out.append(shlex.quote("".join(text)))
        elif ch in "'\"":
            quote = ch
            out.append(ch)
        else:
            out.append(ch)
        i += 1
    return "".join(out)


def strip_prefix(words: list) -> list:
    """Drop leading env assignments and wrappers such as `sudo`, `env`, `time`."""
    while words and ("=" in words[0] and not words[0].startswith("-") or words[0] in COMMAND_WRAPPERS):
        words = words[1:]
    return words


def git_words(words: list):
    """Return (subcommand, args) when the words run git, else None."""
    words = strip_prefix(words)
    if not words or words[0].rsplit("/", 1)[-1] != "git":
        return None
    rest = words[1:]
    while rest and rest[0].startswith("-"):
        rest = rest[2:] if rest[0] in GIT_OPTIONS_WITH_VALUE else rest[1:]
    if not rest:
        return None
    return rest[0], rest[1:]


def git_base(stage: list, cwd: str) -> str:
    """The folder git works in: cwd, moved by each `git -C <dir>`."""
    words = strip_prefix(stage)
    base = cwd or os.getcwd()
    rest = words[1:]
    while rest and rest[0].startswith("-"):
        if rest[0] == "-C" and len(rest) > 1:
            base = os.path.join(base, rest[1])
        rest = rest[2:] if rest[0] in GIT_OPTIONS_WITH_VALUE else rest[1:]
    return base


def pipelines(code: str, cwd: str = ""):
    """Split a command line into pipelines, each a list of stages (word lists),
    paired with the folder it runs in: cwd, moved by each `cd` (after_cd) and
    put back when the `( ... )` subshell that ran the `cd` closes.
    Return None when it cannot be tokenised."""
    lexer = shlex.shlex(code, posix=True, punctuation_chars="();<>|&\n")
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    lexer.commenters = ""
    try:
        words = list(lexer)
    except ValueError:
        return None
    folder, saved = cwd or os.getcwd(), []
    result, stages, stage = [], [], []
    for word in words + [";"]:  # the closing ";" ends the last pipeline
        if word in {"|", "|&"}:
            stages.append(stage)
            stage = []
        elif word and set(word) <= set("&;\n()|"):
            stages.append(stage)
            pipeline = [s for s in stages if s]
            if pipeline:
                result.append((pipeline, folder))
                folder = after_cd(pipeline, folder)
            stages, stage = [], []
            for char in word:
                if char == "(":
                    saved.append(folder)
                elif char == ")" and saved:
                    folder = saved.pop()
        else:
            stage.append(word)
    return result


def after_cd(pipeline: list, folder: str) -> str:
    """The folder the next command runs in. Only a `cd` that is a pipeline on
    its own moves it: one inside a pipe runs in a subshell. `cd -` and a
    folder named through a variable cannot be followed and leave it as is."""
    words = strip_prefix(pipeline[0]) if len(pipeline) == 1 else []
    if not words or words[0] != "cd":
        return folder
    args = [w for w in words[1:] if w not in CD_OPTIONS]
    target = args[0] if args else "~"
    if target == "-" or "$" in target:
        return folder
    return os.path.normpath(os.path.join(folder, os.path.expanduser(target)))


def simple_commands(code: str, cwd: str = "") -> list:
    """Every simple command's words, with the folder it runs in (cwd, moved by
    each `cd`). Quote-aware when the line parses, so a message line inside
    quotes is not a command; split by regex, without folders, otherwise."""
    parsed = pipelines(code, cwd)
    if parsed is None:
        return [(tokens(segment), cwd or os.getcwd()) for segment in SEGMENT_SPLIT.split(code)]
    return [(stage, folder) for pipeline, folder in parsed for stage in pipeline]


def is_text_command(stage: list) -> bool:
    """True when the stage runs a command whose text lands in the repository or on GitHub."""
    call = git_words(stage)
    if call:
        return call[0] in GIT_TEXT_SUBCOMMANDS
    words = strip_prefix(stage)
    return (len(words) > 1 and words[0].rsplit("/", 1)[-1] == "gh"
            and words[1] in GH_TEXT_SUBCOMMANDS)


def message_files(stage: list) -> list:
    """File names given to -F/--file/--body-file, `-` (stdin) left out."""
    names = []
    for i, word in enumerate(stage):
        following = stage[i + 1] if i + 1 < len(stage) else None
        if word in MESSAGE_FILE_OPTIONS:
            if following is not None:
                names.append(following)
        elif word.startswith(("--file=", "--body-file=", "--notes-file=")):
            names.append(word.split("=", 1)[1])
        elif word.startswith("-") and not word.startswith("--"):
            # A bundle of short options: `-aF msg`, `-aFmsg`.
            for j, flag in enumerate(word[1:], 1):
                if flag == "F":
                    value = word[j + 1:] or following
                    if value is not None:
                        names.append(value)
                    break
                if flag in SHORT_OPTIONS_WITH_VALUE:
                    break
    return [n for n in names if n != "-"]


def read_message_file(base: str, name: str) -> str:
    # Only regular files: opening a fifo or a device such as /dev/tty would block
    # the hook. A missing file is normal (the commit is about to fail anyway);
    # there is then nothing to check.
    path = os.path.join(base, name)
    if not os.path.isfile(path):
        return ""
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read(MESSAGE_FILE_MAX_BYTES)
    except OSError:
        return ""


def git_safety(command: str) -> list:
    found = []
    for words, _ in simple_commands(command):
        call = git_words(words)
        if not call:
            continue
        sub, args = call
        if sub == "add" and any(a in {"-A", "--all", ".", ":/"} for a in args):
            found.append("`git add -A` / `git add .` stages everything; stage named paths (§6)")
        elif sub == "push" and (
            any(a in {"--force", "-f"} or (a.startswith("-") and not a.startswith("--") and "f" in a) for a in args)
            or any(a.startswith("+") for a in args)
        ) and not any(a.startswith("--force-with-lease") for a in args):
            found.append("plain force push; use `--force-with-lease` and confirm with the user first (§9)")
        elif sub == "reset" and "--hard" in args:
            found.append("`git reset --hard` discards work; look at `git status` and confirm with the user first (§9)")
        elif sub == "clean" and any(a.startswith("-") and not a.startswith("--") and "f" in a or a == "--force" for a in args):
            found.append("`git clean -f` deletes untracked files; run `git clean -n` and confirm with the user first (§9)")
    return found


def attribution(command: str, code: str, bodies: list, cwd: str) -> list:
    """Warn when a commit, tag, note, PR, issue or release text carries AI
    attribution: in its own arguments, in what is piped into it, in a heredoc
    feeding it, or in the file given to -F/--body-file. The same words
    anywhere else (a test file, a grep) are not a commit text."""
    found = ["AI attribution in a commit/PR/issue text (Co-Authored-By or 'Generated with Claude'); "
             "remove it, the global rules forbid it everywhere"]
    parsed = pipelines(code, cwd)
    if parsed is None:
        return found if TEXT_COMMANDS.search(command) and ATTRIBUTION.search(command) else []
    if not any(is_text_command(stage) for pipeline, _ in parsed for stage in pipeline):
        return []  # nothing here carries text, so no file needs reading

    def fed(words: list) -> str:
        return "\n".join(bodies[int(n)] for w in words for n in HEREDOC_MARKER_FIND.findall(w)
                         if int(n) < len(bodies))

    written = {}  # full path -> text of the command (and heredoc) that writes it

    def path(folder: str, name: str) -> str:
        return os.path.normpath(os.path.join(folder, os.path.expanduser(name)))

    def source(folder: str, name: str) -> str:
        full = path(folder, name)
        return written[full] if full in written else read_message_file(folder, name)

    for pipeline, folder in parsed:
        for stage in pipeline:
            words = strip_prefix(stage)
            name = words[0].rsplit("/", 1)[-1] if words else ""
            redirect = next((i for i, w in enumerate(words) if w in {">", ">>", "<"}), len(words))
            files = [w for w in words[1:redirect] if not w.startswith("-")] if name in COPY_COMMANDS else []
            text = " ".join(stage) + "\n" + fed(stage)
            for i, word in enumerate(words[:-1]):
                if word in {">", ">>"}:
                    written[path(folder, words[i + 1])] = text + "".join("\n" + source(folder, f) for f in files)
            if name == "cp" and len(files) > 1:
                written[path(folder, files[-1])] = "".join("\n" + source(folder, f) for f in files[:-1])
    for pipeline, folder in parsed:
        if not any(is_text_command(stage) for stage in pipeline):
            continue
        words = [w for stage in pipeline for w in stage]
        text = " ".join(words) + "\n" + fed(words)
        for stage in pipeline:
            if is_text_command(stage):
                base = git_base(stage, folder) if git_words(stage) else folder
                for name in message_files(stage):
                    text += "\n" + source(base, name)
        if ATTRIBUTION.search(text):
            return found
    return []


def gate_pipe(command: str) -> list:
    if "pipefail" in command:
        return []
    for chain in CHAIN_SPLIT.split(command):
        stages = PIPE_SPLIT.split(chain)
        if len(stages) > 1 and any(GATE.match(COMMAND_PREFIX.sub("", stage, count=1)) for stage in stages[:-1]):
            return ["a build/test/lint command is piped without `set -o pipefail`, so the exit code "
                    "is the last command's; add `set -o pipefail` or run the gate unpiped (§1)"]
    return []


def commits(command: str, cwd: str) -> list:
    """Return (arguments, folder git works in) for every `git commit` in the command."""
    result = []
    for words, folder in simple_commands(command, cwd):
        call = git_words(words)
        if call and call[0] == "commit":
            result.append((call[1], git_base(words, folder)))
    return result


def staged_secrets(command: str, cwd: str) -> list:
    found_commits = commits(command, cwd)
    if not found_commits:
        return []
    commit_args = [args for args, _ in found_commits]
    bases = sorted({base for _, base in found_commits})
    diffs = [["git", "diff", "--cached", "-U0", "--no-color"]]
    if any(a == "--all" or (a.startswith("-") and not a.startswith("--") and "a" in a) for args in commit_args for a in args):
        diffs.append(["git", "diff", "-U0", "--no-color"])
    hits = set()
    for base in bases:
        if not os.path.isdir(base):
            continue  # no such folder: the commit cannot run there either
        for diff in diffs:
            try:
                out = subprocess.run(diff, cwd=base, capture_output=True, text=True,
                                     timeout=GIT_TIMEOUT_SECONDS, check=False).stdout
            except (OSError, subprocess.SubprocessError) as exc:
                print(f"check-bash-command: secret scan skipped in {base}: {exc}", file=sys.stderr)
                break
            current = "?"
            for line in out.splitlines():
                if line.startswith("+++ "):
                    current = line[6:] if line.startswith("+++ b/") else line[4:]
                elif line.startswith("+"):
                    for name, pattern in SECRETS:
                        if pattern.search(line):
                            hits.add(f"{current}: {name}")
    if not hits:
        return []
    return ["staged changes look like secrets (" + "; ".join(sorted(hits)) + "); read `git diff --cached`, "
            "move real values to the secret store and rotate any that were real (§9)"]


def memsearch_args(words: list):
    """The arguments of a memsearch call, also one run through `uv run` or a
    launcher such as `uvx`; None when the words do not run memsearch."""
    words = strip_prefix(words)
    names = [w.rsplit("/", 1)[-1] for w in words]
    if names[:1] == ["memsearch"]:
        return words[1:]
    launched = names[:2] == ["uv", "run"] or bool(names) and names[0] in MEMSEARCH_LAUNCHERS
    if launched and "memsearch" in names:
        return words[names.index("memsearch") + 1:]
    return None


def milvus_uri(args: list):
    """The value given to --milvus-uri, or None when there is none."""
    for i, arg in enumerate(args):
        if arg == "--milvus-uri":
            return args[i + 1] if i + 1 < len(args) else ""
        if arg.startswith("--milvus-uri="):
            return arg.split("=", 1)[1]
    return None


def project_root(start: str) -> str:
    """The folder whose .memsearch the memsearch plugin uses: CLAUDE_PROJECT_DIR
    (else the folder memsearch runs in), moved to its git root."""
    base = os.environ.get("CLAUDE_PROJECT_DIR", "")
    if not os.path.isdir(base):
        base = start
    try:
        out = subprocess.run(["git", "-C", base, "rev-parse", "--show-toplevel"], capture_output=True,
                             text=True, timeout=GIT_TIMEOUT_SECONDS, check=False)
    except (OSError, subprocess.SubprocessError) as exc:
        print(f"check-bash-command: git root not found for {base}: {exc}", file=sys.stderr)
        return os.path.realpath(base)
    return os.path.realpath(out.stdout.strip() if out.returncode == 0 and out.stdout.strip() else base)


def memsearch_folder(command: str, cwd: str) -> list:
    """`memsearch` run inside the project but outside its root, so the relative
    `milvus.uri` opens an index other than the project's. A root in the home
    folder is skipped: `~/.memsearch` is memsearch's own config folder."""
    home = os.path.realpath(os.path.expanduser("~"))
    for words, start in simple_commands(command, cwd):
        args = memsearch_args(words)
        if not args or args[0] in MEMSEARCH_NO_INDEX or "--help" in args:
            continue
        uri = milvus_uri(args)
        if uri is not None and (uri.startswith(("/", "~")) or "://" in uri):
            continue  # an absolute path or a server: the folder does not matter
        start = os.path.realpath(start)
        root = project_root(start)
        index = os.path.join(root, MEMSEARCH_INDEX)
        opened = os.path.normpath(os.path.join(start, uri or MEMSEARCH_INDEX))
        inside = start == root or start.startswith(root + os.sep)
        if root != home and inside and opened != index and os.path.exists(index):
            return [f"`memsearch` runs in `{start}`, so the relative `milvus.uri` opens `{opened}` instead of "
                    f"the project index `{index}`, and makes a new, empty index if none is there. Run it from "
                    f"`{root}` or pass `--milvus-uri {index}`, and delete a new `.memsearch/` that holds only "
                    "`milvus.db` (guides/plugins/memsearch.md)"]
    return []


def launched(words: list) -> list:
    """The words of the command a launcher line runs: env assignments, `sudo -E`,
    `timeout 600`, `nohup` and the like dropped."""
    while words:
        launcher = words[0].rsplit("/", 1)[-1]
        if "=" in words[0] and not words[0].startswith("-"):
            words = words[1:]
            continue
        if launcher not in LAUNCHERS:
            break
        words = words[1:]
        while words and words[0].startswith("-") and words[0] != "-":
            option, words = words[0], words[1:]
            if option == "--":
                break
            if option in LAUNCHERS[launcher]:
                words = words[1:]
        if launcher == "timeout":
            words = words[1:]  # the duration
    return words


def command_names(words: list) -> list:
    """The command word's base name and the words after it that are not
    options or option values; `python -m pip` reads as `pip`."""
    words = launched(words)
    if len(words) > 1 and PYTHON_NAMES.match(words[0].rsplit("/", 1)[-1]) and words[1] == "-m":
        words = words[2:]
    if not words:
        return []
    names, skip = [words[0].rsplit("/", 1)[-1]], False
    takes_value = OPTIONS_WITH_VALUE.get(names[0], set())
    for word in words[1:]:
        if skip:
            skip = False
        elif word.startswith("-"):
            skip = word in takes_value
        else:
            names.append(word)
    return names


def curl_saves(words: list) -> bool:
    """curl writing to a file: -O or -o (also in a bundle such as -fsSLO), a
    long output option, or a `>` redirect that is not stderr or /dev/null.
    -o /dev/null and -o - keep nothing."""
    i = 1
    while i < len(words):
        word = words[i]
        if word in CURL_REMOTE_NAME:
            return True
        if word == CURL_OUTPUT or word.startswith(CURL_OUTPUT + "="):
            target = word.partition("=")[2] if "=" in word else (words[i + 1] if i + 1 < len(words) else "")
            if target not in CURL_DISCARD:
                return True
        elif re.fullmatch(r"-[A-Za-z]+", word):
            for j, letter in enumerate(word[1:], 1):
                if letter == "O":
                    return True
                if letter in CURL_SHORT_WITH_VALUE:
                    value = word[j + 1:]
                    if not value:
                        value = words[i + 1] if i + 1 < len(words) else ""
                        i += 1
                    if letter == "o" and value not in CURL_DISCARD:
                        return True
                    break
        elif word in {">", ">>"} and words[i - 1] != "2" and words[i + 1:i + 2] != ["/dev/null"]:
            return True
        i += 1
    return False


def download(stage: list, next_stage: list) -> str:
    """The download one simple command makes, named for the message; "" if none."""
    stage = launched(stage)
    if stage and stage[0].rsplit("/", 1)[-1] in SHELLS:  # `bash -c '...'` runs the string
        for i, word in enumerate(stage[1:], 1):
            if not word.startswith("-"):
                break
            if re.fullmatch(r"-[A-Za-z]*c[A-Za-z]*", word):
                inner, _ = downloads(stage[i + 1] if i + 1 < len(stage) else "", "")
                return inner[0] if inner else ""
    git = git_words(stage)
    names = ["git", git[0]] + [w for w in git[1] if not w.startswith("-")] if git else command_names(stage)
    for size in range(min(len(names), DOWNLOAD_WORDS_MAX), 0, -1):
        if tuple(names[:size]) in DOWNLOADS:
            return " ".join(names[:size])
    if names[:1] == ["curl"] and curl_saves(stage):
        return "curl to a file"
    shell = command_names(next_stage)[:1]
    if names[:1] and names[0] in FETCHERS and shell and shell[0] in SHELLS:
        return f"{names[0]} piped into {shell[0]}"
    return ""


def downloads(code: str, cwd: str):
    """(the downloads the command line makes, every word in it)."""
    parsed = pipelines(code, cwd)
    lines = [p for p, _ in parsed] if parsed is not None else [[tokens(s)] for s in SEGMENT_SPLIT.split(code)]
    found = [download(stage, pipeline[i + 1] if i + 1 < len(pipeline) else [])
             for pipeline in lines for i, stage in enumerate(pipeline)]
    return [what for what in found if what], [w for pipeline in lines for stage in pipeline for w in stage]


class NetworkError(Exception):
    """nmcli or netsh could not tell which network is in use."""


class NoNetworkTool(NetworkError):
    """nmcli is not installed (macOS, WSL, Linux without NetworkManager), or
    on Windows netsh finds no Wi-Fi to read, so the network cannot be read here."""


def nmcli(*args: str) -> str:
    try:
        out = subprocess.run(["nmcli", *args], capture_output=True, text=True, check=False,
                             timeout=NETWORK_TIMEOUT_SECONDS, env={**os.environ, "LC_ALL": "C"})
    except FileNotFoundError as exc:
        raise NoNetworkTool("nmcli is not installed, so the network cannot be read") from exc
    except (OSError, subprocess.SubprocessError) as exc:
        raise NetworkError(f"nmcli did not run: {exc}") from exc
    if out.returncode != 0:
        raise NetworkError(f"`nmcli {' '.join(args)}` failed: {out.stderr.strip()}")
    return out.stdout


def netsh(*args: str) -> str:
    program = os.path.join(os.environ.get("SystemRoot", DEFAULT_SYSTEM_ROOT), "System32", "netsh.exe")
    try:
        out = subprocess.run([program, *args], capture_output=True, text=True, encoding=NETSH_ENCODING,
                             errors="replace", check=False, timeout=NETWORK_TIMEOUT_SECONDS)
    except FileNotFoundError as exc:
        raise NoNetworkTool(f"{program} is not there, so the network cannot be read") from exc
    except (OSError, subprocess.SubprocessError) as exc:
        raise NetworkError(f"netsh did not run: {exc}") from exc
    if out.returncode != 0:
        raise NetworkError(f"`netsh {' '.join(args)}` failed: {(out.stdout + out.stderr).strip()}")
    return out.stdout


def on_windows() -> bool:
    return platform.system().startswith(WINDOWS_SYSTEMS)


def terse_fields(line: str) -> list:
    """Split a line of `nmcli -t` output, which escapes `:` and `\\` with `\\`."""
    fields, field, chars = [], "", iter(line)
    for char in chars:
        if char == "\\":
            field += next(chars, "")
        elif char == ":":
            fields.append(field)
            field = ""
        else:
            field += char
    return fields + [field]


def main_networks_path() -> str:
    folder = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude")
    return os.path.join(folder, MAIN_NETWORKS_FILE)


def main_networks() -> set:
    """The person's main lines, one Wi-Fi or connection name per line."""
    try:
        with open(main_networks_path(), encoding="utf-8") as fh:
            lines = [line.strip() for line in fh]
    except FileNotFoundError:
        return set()
    return {line for line in lines if line and not line.startswith("#")}


def uplinks() -> list:
    """(device, type, connection name, network name) of each connected line
    that carries internet traffic; the network name of a Wi-Fi is its SSID.
    On Windows each connected Wi-Fi, under its SSID, which also names its profile."""
    if on_windows():
        try:
            shown = netsh("wlan", "show", "interfaces")
        except NetworkError as exc:
            if WLAN_SERVICE in str(exc):
                raise NoNetworkTool(f"no Wi-Fi service: {exc}") from exc
            raise
        ssids = [ssid for ssid in WLAN_SSID.findall(shown) if ssid]
        if not ssids:
            raise NoNetworkTool("no Wi-Fi in use; on Windows only Wi-Fi is read")
        return [(ssid, "wifi", ssid, ssid) for ssid in ssids]
    devices = [terse_fields(line) for line in nmcli("-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device").splitlines()]
    lines = [(dev, kind, conn.strip()) for dev, kind, state, conn in (d for d in devices if len(d) == 4)
             if state.startswith("connected") and kind in UPLINK_TYPES]
    ssids = {}
    if any(kind == "wifi" for _, kind, _ in lines):
        wifi = nmcli("-t", "-f", "ACTIVE,DEVICE,SSID", "device", "wifi", "list", "--rescan", "no")
        ssids = {f[1]: f[2].strip() for f in map(terse_fields, wifi.splitlines()) if len(f) == 3 and f[0] == "yes"}
    return [(dev, kind, conn, ssids.get(dev) or conn) for dev, kind, conn in lines]


def add_network() -> int:
    """Remember the networks in use as main lines: append their names to
    main-networks.txt. Run only after the user chose to. Refused on a hotspot:
    a phone line is never a main line."""
    verdict, detail = network()
    if verdict == "hotspot":
        print(f"no network added: {detail}; a hotspot is never a main line", file=sys.stderr)
        return 1
    try:
        names = list(dict.fromkeys(name for _, _, _, name in uplinks()))
    except NetworkError as exc:
        print(f"no network added: {exc}", file=sys.stderr)
        return 1
    if not names:
        print("no network added: no connected network found", file=sys.stderr)
        return 1
    known = main_networks()
    new = [name for name in names if name not in known]
    path = main_networks_path()
    if new:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a+b") as fh:  # appends always go to the end, after the seek
            fh.seek(0)
            text = fh.read()
            gap = b"\n" if text and not text.endswith(b"\n") else b""
            fh.write(gap + "".join(f"{name}\n" for name in new).encode("utf-8"))
    for name in names:
        print(f"{'added to' if name in new else 'already in'} {path}: {name}")
    return 0


def metered_command(name: str) -> str:
    """The command or setting that marks the network `name` as metered on this
    OS. WSL reports Linux, with "microsoft" in its kernel release; its Wi-Fi
    belongs to Windows."""
    system, release = platform.system(), platform.release().lower()
    if system == "Darwin":
        return f"System Settings > Wi-Fi > Details next to `{name}` > Low Data Mode (macOS has no command for it)"
    if system.startswith(WINDOWS_SYSTEMS) or system == "Linux" and "microsoft" in release:
        return f'`netsh wlan set profileparameter name="{name}" cost=Fixed` in an administrator Windows terminal'
    if system == "Linux":
        return f"`nmcli connection modify {shlex.quote(name)} connection.metered yes` (applies from the next connect)"
    return f"the network settings of {system or 'this system'}; no command is known for it"


def print_metered_commands() -> int:
    """Print how to mark each Wi-Fi in use as metered on this OS; with a
    placeholder name when nmcli cannot list them."""
    try:
        names = [conn for _, kind, conn, _ in uplinks() if kind == "wifi"]
    except NetworkError as exc:
        print(f"network not read ({exc}); put the Wi-Fi name in place of <network name>", file=sys.stderr)
        names = []
    for name in names or ["<network name>"]:
        print(metered_command(name))
    return 0


def line_state(dev: str):
    """(metered, driver) of a line in use: nmcli's GENERAL.METERED and
    GENERAL.DRIVER. On Windows the cost of the Wi-Fi profile, as `yes (cost
    Fixed)` when metered, and no driver."""
    if on_windows():
        try:
            found = WLAN_COST.search(netsh("wlan", "show", "profiles", f"name={dev}"))
            cost = found.group(1) if found else "not read"
        except NetworkError as exc:
            # The profile may have another name than the SSID, or one the console
            # code page garbled; the name checks still run without its cost.
            cost = f"not read: {exc}"
        return ("yes" if cost in METERED_COSTS else "no") + f" (cost {cost})", ""
    shown = nmcli("-g", "GENERAL.METERED,GENERAL.DRIVER", "device", "show", dev).splitlines()
    metered, driver = (shown + ["", ""])[:2]
    return metered, driver


def network():
    """(verdict, detail). Verdicts: `hotspot` (a sign of a phone or mobile
    line), `unknown` (main lines are listed but none is in use, a name that may
    be a mobile router's, or nmcli or netsh cannot tell), `main`, and `open` (no
    main lines listed and no sign, or no tool or Wi-Fi to read the network from)."""
    main = main_networks()
    try:
        signs, doubts, names, on_main = [], [], [], False
        for dev, kind, conn, name in uplinks():
            names.append(f"{kind} `{name}`")
            if kind in MOBILE_TYPES:
                signs.append(f"`{name}` is a {MOBILE_TYPES[kind]}")
                continue
            metered, driver = line_state(dev)
            if metered.startswith("yes"):
                signs.append(f"`{name}` is metered ({metered})")
            if driver in TETHER_DRIVERS:
                signs.append(f"`{name}` is {TETHER_DRIVERS[driver]}")
            if name in main or conn in main:
                on_main = True
            elif kind == "wifi" and HOTSPOT_NAME.search(name):
                sign = f"Wi-Fi `{name}` has a phone or mobile-router name"
                if not metered.startswith("yes"):
                    sign += (f" but is not marked metered; offer to mark it, and only on the user's yes "
                             f"use {metered_command(conn)}")
                signs.append(sign)
            elif kind == "wifi" and MAYBE_MOBILE_NAME.search(name):
                doubts.append(f"Wi-Fi `{name}` has a name a mobile router may have")
    except NoNetworkTool as exc:
        return "open", str(exc)
    except NetworkError as exc:
        return ("unknown" if main else "open"), str(exc)
    in_use = ", ".join(names) or "no connected network"
    if signs:
        return "hotspot", "; ".join(signs)
    if doubts:
        return "unknown", "; ".join(doubts) + f", and it is not listed in {MAIN_NETWORKS_FILE}"
    if not main:
        return "open", f"{in_use}; no main lines listed in {MAIN_NETWORKS_FILE}"
    if on_main:
        return "main", in_use
    return "unknown", f"{in_use}, not listed in {MAIN_NETWORKS_FILE}"


def download_block(code: str, cwd: str) -> str:
    """Why a download must wait for the user; "" when it may run."""
    found, words = downloads(code, cwd)
    if not found or DOWNLOAD_APPROVED in words:
        return ""
    sizes = [float(m.group(1)) for m in map(DOWNLOAD_SIZE.match, words) if m]
    if sizes and max(sizes) < SMALL_DOWNLOAD_MB:
        return ""
    verdict, detail = network()
    if verdict in {"main", "open"}:
        return ""
    where = "a phone hotspot or mobile line" if verdict == "hotspot" else "not a known main line"
    remember = "" if verdict == "hotspot" else (
        f" When the network can be read, also offer \"yes, and remember this network as a main line\"; on that "
        f"answer, run `{shlex.quote(sys.executable)} -X utf8 {shlex.quote(os.path.realpath(__file__))} "
        f"{ADD_NETWORK_FLAG}` first.")
    return (f"{', '.join(f'`{what}`' for what in found)} downloads data, and the network is {where}: {detail}. "
            f"Blocked before any data was used (guides/core/network-downloads.md). Estimate the whole download. "
            f"Under {SMALL_DOWNLOAD_MB} MB: run it again with `DOWNLOAD_MB=<estimate>` in front of the command. "
            f"{SMALL_DOWNLOAD_MB} MB or more, or not known: ask the user through AskUserQuestion, naming what, "
            f"the rough size, why, and a way without the download; on yes, run it again with "
            f"`{DOWNLOAD_APPROVED}` in front.{remember}")


def checks(event: object):
    """(reason to block, warnings) for a Bash call; ("", []) for any other."""
    if not isinstance(event, dict) or event.get("tool_name") != "Bash":
        return "", []
    tool_input = event.get("tool_input")
    command = tool_input.get("command") if isinstance(tool_input, dict) else None
    if not isinstance(command, str):
        return "", []
    cwd = event.get("cwd")
    cwd = cwd if isinstance(cwd, str) else ""
    code, bodies = split_heredocs(command)
    code = ansi_c_quotes(LINE_CONTINUATION.sub(" ", code))
    block = download_block(code, cwd)
    if block:
        return block, []
    return "", (git_safety(code) + attribution(command, code, bodies, cwd) + gate_pipe(code)
                + staged_secrets(code, cwd) + memsearch_folder(code, cwd))


def main() -> int:
    if sys.argv[1:] == [NETWORK_FLAG]:
        verdict, detail = network()
        print(f"{verdict}: {detail}")
        return 0
    if sys.argv[1:] == [ADD_NETWORK_FLAG]:
        return add_network()
    if sys.argv[1:] == [METERED_COMMAND_FLAG]:
        return print_metered_commands()
    try:
        event = json.load(sys.stdin)
    except ValueError:
        return 0
    try:
        block, found = checks(event)
    except Exception as exc:  # a broken check must never block or break a session
        print(f"check-bash-command: check failed, command let through: {exc!r}", file=sys.stderr)
        return 0
    if block:
        json.dump({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                          "permissionDecisionReason": block}}, sys.stdout)
        return 0
    if not found:
        return 0
    reminder = ("This command runs anyway (warn-only hook), but it breaks a rule: " +
                " | ".join(found) + ". Undo or fix it now if it should not have run.")
    json.dump(
        {"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": reminder}},
        sys.stdout,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
