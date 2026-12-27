#!/usr/bin/env bash
# Installs the Claude rules pack into ~/.claude, filling in the details that
# differ per person. Safe to re-run: every file it would overwrite is backed up
# next to the original first.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${CLAUDE_HOME:-$HOME/.claude}"
STAMP="$(date +%Y%m%d-%H%M%S)"

REPLY_LANGUAGE=""
OWNER_NAME=""
CALL_NAME=""
OWNER_GITHUB=""
OWNER_EMAIL=""
PROJECT_ROOT=""
MAIN_NETWORKS=""
MAIN_NETWORKS_GIVEN=""
WITH_PROJECT_LOCATION=""
WITH_OTHER_MODELS=""
WITH_LAUNCHER=""
WITH_STATUSLINE=""
WITH_PLUGINS=""
WITH_SECURITY_AUDIT=""
INSTALL_DEPS=""
ASSUME_YES=""
PRUNE_KEEP=""

usage() {
  cat >&2 <<'USAGE'
usage: ./install.sh [options]

  --language <name>      Language Claude replies in (default: English)
  --name <full name>     Name used as owner/author/decider in projects
  --call-name <name>     Name Claude calls you by (default: first word of --name)
  --github <handle>      GitHub username
  --email <address>      Contact email (default: derived from GitHub)
  --project-root <path>  Where projects live (default: ~/claude)
  --main-networks <a,b>  Wi-Fi or connection names of your main lines, where
                         downloads need no question; "" lists none (default:
                         keep main-networks.txt; asked when nmcli is present
                         and on Windows)
  --with-project-location
                         Load the add-on rule that keeps every project under
                         the project root (default with -y)
  --no-project-location  Leave that rule out
  --with-other-models    Let Claude hand plain text work to Gemini, OpenRouter,
                         OpenAI or a local model through ask-llm, which comes
                         with the launcher (default with -y: the earlier choice)
  --no-other-models      Keep plain text work inside Claude (Haiku subagents)
  --with-launcher        Also install the runclaude launcher
  --no-launcher          Skip the launcher without asking
  --with-statusline      Install the statusline for this OS and register it
  --no-statusline        Skip the statusline without asking
  --with-plugins         Install the plugin set, enable it, turn on auto-update
  --no-plugins           Skip the plugins without asking
  --with-security-audit  Install the security-audit skill with the skills CLI
  --no-security-audit    Skip that skill without asking
  --install-deps         Install missing statusline tools without asking
  --no-deps              Never install tools; just report what is missing
  --prune-backups <N>    Only clean up: keep the backups of the newest N runs,
                         list the older ones and delete them after you type yes
                         (never under -y or without a terminal); installs nothing
  -y, --yes              Accept every detected default, ask nothing
  -h, --help             This text
USAGE
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --language) REPLY_LANGUAGE="${2:-}"; shift 2 ;;
    --name) OWNER_NAME="${2:-}"; shift 2 ;;
    --call-name) CALL_NAME="${2:-}"; shift 2 ;;
    --github) OWNER_GITHUB="${2:-}"; shift 2 ;;
    --email) OWNER_EMAIL="${2:-}"; shift 2 ;;
    --project-root) PROJECT_ROOT="${2:-}"; shift 2 ;;
    --main-networks) MAIN_NETWORKS="${2:-}"; MAIN_NETWORKS_GIVEN=yes; shift 2 ;;
    --with-project-location) WITH_PROJECT_LOCATION=yes; shift ;;
    --no-project-location) WITH_PROJECT_LOCATION=no; shift ;;
    --with-other-models) WITH_OTHER_MODELS=yes; shift ;;
    --no-other-models) WITH_OTHER_MODELS=no; shift ;;
    --with-launcher) WITH_LAUNCHER=yes; shift ;;
    --no-launcher) WITH_LAUNCHER=no; shift ;;
    --with-statusline) WITH_STATUSLINE=yes; shift ;;
    --with-plugins) WITH_PLUGINS=yes; shift ;;
    --no-plugins) WITH_PLUGINS=no; shift ;;
    --with-security-audit) WITH_SECURITY_AUDIT=yes; shift ;;
    --no-security-audit) WITH_SECURITY_AUDIT=no; shift ;;
    --no-statusline) WITH_STATUSLINE=no; shift ;;
    --install-deps) INSTALL_DEPS=yes; shift ;;
    --no-deps) INSTALL_DEPS=no; shift ;;
    --prune-backups) PRUNE_KEEP="${2:-}"; shift 2 ;;
    -y|--yes) ASSUME_YES=yes; shift ;;
    -h|--help) usage ;;
    *) echo "unknown option: $1" >&2; usage ;;
  esac
done

# ---------------------------------------------------------------- environment

case "$(uname -s)" in
  Darwin) OS_NAME="macOS"; OS_KIND="macos" ;;
  Linux)
    OS_KIND="linux"
    if [ -r /etc/os-release ]; then
      # shellcheck disable=SC1091
      OS_NAME="$(. /etc/os-release && echo "${PRETTY_NAME:-Linux}")"
    else
      OS_NAME="Linux"
    fi
    grep -qi microsoft /proc/version 2>/dev/null && OS_NAME="$OS_NAME (WSL)"
    ;;
  MINGW*|MSYS*) OS_NAME="Windows (Git Bash)"; OS_KIND="windows" ;;
  *) OS_NAME="$(uname -s)"; OS_KIND="other" ;;
esac

# Git Bash runs Windows programs: Claude Code and the Python of a Windows install
# read C:/ paths, not /c/ ones, and that Python reads files in the ANSI code page
# unless UTF-8 mode is on; settings.json is UTF-8 (ADR-0026). The hooks get the
# same mode through -X utf8 in their command, as they run outside this script.
# A python.org install gives python.exe there; python3 is the Microsoft Store
# alias, which only prints a hint and exits 9009.
PYTHON="python3"
HOOK_PYTHON="python3"
if [ "$OS_KIND" = "windows" ]; then
  DEST="$(cygpath -m "$DEST")"
  export PYTHONUTF8=1
  PYTHON="python"
  HOOK_PYTHON="python -X utf8"
fi

PKG_MANAGER="none"
for CANDIDATE in brew apt-get dnf zypper pacman; do
  if command -v "$CANDIDATE" >/dev/null 2>&1; then PKG_MANAGER="$CANDIDATE"; break; fi
done

# The command a person would type to install a package here, for messages.
pkg_install_cmd() {
  case "$PKG_MANAGER" in
    brew) echo "brew install $*" ;;
    apt-get) echo "sudo apt-get install -y $*" ;;
    dnf) echo "sudo dnf install -y $*" ;;
    zypper) echo "sudo zypper install -y $*" ;;
    pacman) echo "sudo pacman -S $*" ;;
    *) echo "your package manager: $*" ;;
  esac
}

# Installs packages with whatever manager this machine has. Unknown manager:
# name what is missing and let the caller carry on, rather than guess.
pkg_install() {
  [ $# -gt 0 ] || return 0
  case "$PKG_MANAGER" in
    brew) brew install "$@" ;;
    apt-get) sudo apt-get update -qq && sudo apt-get install -y "$@" ;;
    dnf) sudo dnf install -y "$@" ;;
    zypper) sudo zypper install -y "$@" ;;
    pacman) sudo pacman -S --noconfirm "$@" ;;
    *) echo "!! No supported package manager found. Install manually: $*" >&2; return 1 ;;
  esac
}

echo "==> System:  $OS_NAME"
echo "==> Packages: $PKG_MANAGER"
echo "==> Target:  $DEST"

# ------------------------------------------------------------------- identity

# GitHub first: the CLI knows the handle, the display name and often the email.
GH_LOGIN=""; GH_NAME=""; GH_EMAIL=""; GH_ID=""
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  GH_JSON="$(gh api user 2>/dev/null || true)"
  if [ -n "$GH_JSON" ] && command -v "$PYTHON" >/dev/null 2>&1; then
    eval "$(printf '%s' "$GH_JSON" | "$PYTHON" -c '
import json, sys, shlex
d = json.load(sys.stdin)
for key, field in (("GH_LOGIN", "login"), ("GH_NAME", "name"), ("GH_EMAIL", "email"), ("GH_ID", "id")):
    value = d.get(field)
    print(key + "=" + shlex.quote(str(value) if value else ""))
' 2>/dev/null || true)"
  fi
  [ -n "$GH_LOGIN" ] && echo "==> GitHub:  @$GH_LOGIN${GH_NAME:+ ($GH_NAME)}"
fi
[ -n "$GH_LOGIN" ] || echo "==> GitHub:  not signed in (gh auth login) — will ask"

ask() { # ask <prompt> <default> -> echoes the answer
  local prompt="$1"
  local default="$2"
  local answer=""
  if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    printf '%s\n' "$default"
    return
  fi
  read -r -p "$prompt${default:+ [$default]}: " answer </dev/tty || true
  printf '%s\n' "${answer:-$default}"
}

# Steps that change something outside ~/.claude — your shell rc, your global git
# identity, an interactive login — are never taken silently. Without a terminal,
# and under -y, the answer is no and the command is printed instead.
ask_change() { # ask_change <prompt> -> echoes yes or no
  if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    printf 'no\n'
    return
  fi
  ask "$1" 'yes'
}

# ------------------------------------------------------------ prune backups

# Every run backs up what it replaces as <file>.backup-<STAMP>, and nothing else
# ever removes them (ADR-0002). --prune-backups is the one deleting path: it
# touches only files the installer itself writes, keeps the newest N run stamps,
# and deletes only after an explicit "yes" typed in a terminal (ADR-0010).
if [ -n "$PRUNE_KEEP" ]; then
  case "$PRUNE_KEEP" in
    ''|*[!0-9]*|0) echo "!! --prune-backups needs a whole number of runs to keep, 1 or more" >&2; exit 2 ;;
  esac
  BACKUP_LIST="$(
    { find "$DEST" -maxdepth 1 -type f -name '*.backup-*'
      for d in guides templates hooks bin skill-backups; do
        [ -d "$DEST/$d" ] && find "$DEST/$d" -type f -name '*.backup-*'
      done
    } | grep -E '\.backup-[0-9]{8}-[0-9]{6}$' | sort || true
  )"
  if [ -z "$BACKUP_LIST" ]; then
    echo "    no installer backups under $DEST"
    exit 0
  fi
  STAMPS="$(printf '%s\n' "$BACKUP_LIST" | sed -E 's/.*\.backup-//' | sort -u)"
  KEEP_STAMPS="$(printf '%s\n' "$STAMPS" | tail -n "$PRUNE_KEEP")"
  OLD_FILES="$(printf '%s\n' "$BACKUP_LIST" | grep -v -F -f <(printf '.backup-%s\n' $KEEP_STAMPS) || true)"
  echo "    runs with backups: $(printf '%s\n' "$STAMPS" | wc -l | tr -d ' '), keeping the newest $PRUNE_KEEP:"
  printf '      %s\n' $KEEP_STAMPS
  if [ -z "$OLD_FILES" ]; then
    echo "    nothing older to delete"
    exit 0
  fi
  echo "    would delete $(printf '%s\n' "$OLD_FILES" | wc -l | tr -d ' ') files:"
  printf '%s\n' "$OLD_FILES" | sed 's/^/      /'
  if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    echo "    nothing deleted: run it in a terminal without -y to confirm"
    exit 0
  fi
  ANSWER="$(ask 'Type yes to delete these files' 'no')"
  if [ "$ANSWER" = "yes" ]; then
    printf '%s\n' "$OLD_FILES" | while IFS= read -r f; do rm -f -- "$f"; done
    echo "    deleted"
  else
    echo "    nothing deleted"
  fi
  exit 0
fi

[ -n "$REPLY_LANGUAGE" ] || REPLY_LANGUAGE="$(ask 'Language Claude should reply in' 'English')"
[ -n "$OWNER_NAME" ] || OWNER_NAME="$(ask 'Your name (owner/author/ADR decider)' "${GH_NAME:-$(git config --global user.name 2>/dev/null || true)}")"
# The short name Claude uses in replies and questions; the full name stays for
# owner and author fields. Many people go by a name other than their first one.
[ -n "$CALL_NAME" ] || CALL_NAME="$(ask 'Name Claude should call you' "${OWNER_NAME%% *}")"
[ -n "$OWNER_GITHUB" ] || OWNER_GITHUB="$(ask 'Your GitHub username' "$GH_LOGIN")"

# A GitHub account without a public email still has a stable noreply address,
# which is what most people want in commits anyway.
DEFAULT_EMAIL="$GH_EMAIL"
if [ -z "$DEFAULT_EMAIL" ] && [ -n "$GH_ID" ] && [ -n "$OWNER_GITHUB" ]; then
  DEFAULT_EMAIL="${GH_ID}+${OWNER_GITHUB}@users.noreply.github.com"
fi
[ -n "$DEFAULT_EMAIL" ] || DEFAULT_EMAIL="$(git config --global user.email 2>/dev/null || true)"
[ -n "$OWNER_EMAIL" ] || OWNER_EMAIL="$(ask 'Contact email' "$DEFAULT_EMAIL")"

[ -n "$PROJECT_ROOT" ] || PROJECT_ROOT="$(ask 'Where your projects live' "$HOME/claude")"
PROJECT_ROOT="${PROJECT_ROOT%/}"
if [ "$OS_KIND" = "windows" ]; then
  PROJECT_ROOT="$(cygpath -m "$PROJECT_ROOT")"
fi

# The project-location rule is an add-on: some people keep projects anywhere.
# -y keeps it on, which is how earlier versions of the pack behaved.
if [ -z "$WITH_PROJECT_LOCATION" ]; then
  if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    WITH_PROJECT_LOCATION=yes
  else
    ANSWER="$(ask "Keep every project under $PROJECT_ROOT (Claude asks which project to load when started elsewhere)?" 'yes')"
    case "$ANSWER" in [Yy]*) WITH_PROJECT_LOCATION=yes ;; *) WITH_PROJECT_LOCATION=no ;; esac
  fi
fi
PROJECT_LOCATION_IMPORT=""
if [ "$WITH_PROJECT_LOCATION" = "yes" ]; then
  PROJECT_LOCATION_IMPORT="- Project location (all projects under one root): @~/.claude/guides/addons/project-location.md"
fi

# The launcher is settled before the files are written: its bins bring ask-llm,
# which the plain-text trigger row below may name.
if [ -z "$WITH_LAUNCHER" ]; then
  if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    WITH_LAUNCHER=no
  else
    echo
    echo "The optional runclaude launcher (installed to $DEST/bin) opens a project,"
    echo "installs missing tools (git, gh, jq, uv, node, bun, .NET, Claude Code) with"
    echo "$PKG_MANAGER, sets up a memsearch venv, and fast-forwards the default branch"
    echo "when the tree is clean."
    ANSWER="$(ask 'Install it?' 'no')"
    case "$ANSWER" in [Yy]*) WITH_LAUNCHER=yes ;; *) WITH_LAUNCHER=no ;; esac
  fi
fi
if [ "$WITH_LAUNCHER" = "yes" ] && [ "$OS_KIND" != "macos" ] && [ "$OS_KIND" != "linux" ]; then
  echo "!! The launcher supports macOS and Linux only; skipping on $OS_NAME." >&2
  # Its bins are not copied, so the ask-llm step below is skipped too.
  WITH_LAUNCHER=no
fi

# The guide behind the plain-text trigger row. ask-llm hands text to models of
# other providers; some people want no text to leave Anthropic (ADR-0026). The
# default is the choice an earlier install left in CLAUDE.md, else yes, which is
# how earlier versions of the pack behaved. Without ask-llm the row would name a
# program that is not there, so text stays inside Claude.
TEXT_TASKS_IN_CLAUDE="addons/text-tasks-in-claude.md"
if [ "$WITH_LAUNCHER" != "yes" ] && [ ! -x "$DEST/bin/ask-llm" ]; then
  if [ "$WITH_OTHER_MODELS" = "yes" ]; then
    echo "!! ask-llm comes with the launcher (macOS and Linux), which is not installed; plain text work stays inside Claude." >&2
  fi
  WITH_OTHER_MODELS=no
elif [ -z "$WITH_OTHER_MODELS" ]; then
  OTHER_MODELS_DEFAULT=yes
  if grep -qF "guides/$TEXT_TASKS_IN_CLAUDE" "$DEST/CLAUDE.md" 2>/dev/null; then
    OTHER_MODELS_DEFAULT=no
  fi
  if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    WITH_OTHER_MODELS="$OTHER_MODELS_DEFAULT"
  else
    ANSWER="$(ask 'May Claude hand plain text work (drafts, translations) to Gemini, OpenRouter, OpenAI or a local model?' "$OTHER_MODELS_DEFAULT")"
    case "$ANSWER" in [Nn]*) WITH_OTHER_MODELS=no ;; *) WITH_OTHER_MODELS=yes ;; esac
  fi
fi
TEXT_TASKS_GUIDE="tools/ask-llm.md"
if [ "$WITH_OTHER_MODELS" = "no" ]; then
  TEXT_TASKS_GUIDE="$TEXT_TASKS_IN_CLAUDE"
fi

# Main lines for the download network check (guides/core/network-downloads.md).
# Asked only where nmcli or, on Windows, netsh can read it; without a terminal and under -y
# the file is kept as it is. Pressing Enter keeps the names already listed.
MAIN_NETWORKS_FILE="$DEST/main-networks.txt"
if [ -z "$MAIN_NETWORKS_GIVEN" ] && [ -z "$ASSUME_YES" ] && [ -t 0 ] \
   && { command -v nmcli >/dev/null 2>&1 || [ "$OS_KIND" = "windows" ]; }; then
  LISTED=""
  if [ -f "$MAIN_NETWORKS_FILE" ]; then
    LISTED="$({ grep -v '^[[:space:]]*\(#\|$\)' "$MAIN_NETWORKS_FILE" || true; } | paste -sd, - | sed 's/,/, /g')"
  fi
  MAIN_NETWORKS="$(ask 'Wi-Fi names of your main lines (home, office), comma-separated; downloads elsewhere ask first' "$LISTED")"
  MAIN_NETWORKS_GIVEN=yes
fi

MISSING_FIELDS=""
[ -n "$REPLY_LANGUAGE" ] || MISSING_FIELDS="$MISSING_FIELDS language"
[ -n "$OWNER_NAME" ] || MISSING_FIELDS="$MISSING_FIELDS name"
[ -n "$CALL_NAME" ] || MISSING_FIELDS="$MISSING_FIELDS call-name"
[ -n "$OWNER_GITHUB" ] || MISSING_FIELDS="$MISSING_FIELDS github"
[ -n "$OWNER_EMAIL" ] || MISSING_FIELDS="$MISSING_FIELDS email"
if [ -n "$MISSING_FIELDS" ]; then
  echo "!! Missing:$MISSING_FIELDS — pass them as options or run interactively." >&2
  exit 1
fi

echo
echo "    Reply language : $REPLY_LANGUAGE"
echo "    Owner          : $OWNER_NAME (@$OWNER_GITHUB)"
echo "    Called         : $CALL_NAME"
echo "    Email          : $OWNER_EMAIL"
echo "    Project root   : $PROJECT_ROOT"
echo "    Location rule  : $WITH_PROJECT_LOCATION"
echo "    Other models   : $WITH_OTHER_MODELS"
if [ -n "$MAIN_NETWORKS_GIVEN" ]; then
  echo "    Main networks  : ${MAIN_NETWORKS:-none}"
fi
echo

# --------------------------------------------------------------------- write

install_file() { # install_file <relative path>
  local rel="$1"
  local src="$SRC_DIR/$rel"
  local dst="$DEST/${rel#.claude/}"
  local rendered="$dst.installing-$STAMP"
  mkdir -p "$(dirname "$dst")"
  # Placeholders are substituted with a here-doc-free sed: values may contain
  # spaces and non-ASCII, never slashes we care about, so | is a safe delimiter.
  sed -e "s|{{REPLY_LANGUAGE}}|$REPLY_LANGUAGE|g" \
      -e "s|{{OWNER_NAME}}|$OWNER_NAME|g" \
      -e "s|{{CALL_NAME}}|$CALL_NAME|g" \
      -e "s|{{OWNER_GITHUB}}|$OWNER_GITHUB|g" \
      -e "s|{{OWNER_EMAIL}}|$OWNER_EMAIL|g" \
      -e "s|{{PROJECT_ROOT}}|$PROJECT_ROOT|g" \
      -e "s|{{PROJECT_LOCATION_IMPORT}}|$PROJECT_LOCATION_IMPORT|g" \
      -e "s|{{TEXT_TASKS_GUIDE}}|$TEXT_TASKS_GUIDE|g" \
      "$src" > "$rendered"
  # Compare the rendered file, not the template: a template with placeholders
  # never equals its installed copy, so every re-run used to back it up.
  if [ -e "$dst" ] && cmp -s "$rendered" "$dst"; then
    rm -f "$rendered"
    echo "    unchanged  $dst"
    return
  fi
  if [ -e "$dst" ]; then
    cp -p "$dst" "$dst.backup-$STAMP"
    echo "    backed up  ${dst}.backup-$STAMP"
  fi
  mv "$rendered" "$dst"
  echo "    installed  $dst"
}

while IFS= read -r REL; do
  install_file "$REL"
done < <(cd "$SRC_DIR" && find .claude -type f -name '*.md' | sort)

# Guides used to sit flat in guides/; they now live in core/, stacks/, tools/
# and friends. A flat copy left behind would be read as a second, stale rule.
for OLD in agent-working-rules project-tools project-claude-md project-docs \
           docs-updates docs-folder dotnet dotnet-gotchas react ffmpeg \
           child-processes; do
  if [ -f "$DEST/guides/$OLD.md" ]; then
    mv "$DEST/guides/$OLD.md" "$DEST/guides/$OLD.md.backup-$STAMP"
    echo "    moved old  $DEST/guides/$OLD.md.backup-$STAMP"
  fi
done

# Guides that moved between folders; the copy in the old folder would be a
# stale second rule (lsp.md: tools/ to core/, ADR-0017; the docs guides: core/ to features/, ADR-0030).
for OLD in tools/lsp core/project-docs core/docs-updates core/docs-folder; do
  if [ -f "$DEST/guides/$OLD.md" ]; then
    mv "$DEST/guides/$OLD.md" "$DEST/guides/$OLD.md.backup-$STAMP"
    echo "    moved old  $DEST/guides/$OLD.md.backup-$STAMP"
  fi
done

# Placeholders are always {{UPPER_CASE}}; guides may quote other {{ }} syntax
# (GitHub Actions ${{ github.ref }}), which must not count as a leftover. Only
# the files written above are checked: plugins and skills under $DEST use the
# same syntax for their own templates. LC_ALL=C because in some locales
# (Turkish) the range A-Z does not include I.
LEFTOVER="$(cd "$SRC_DIR/.claude" && find . -type f -name '*.md' | sed 's#^\./##' | sort |
  while IFS= read -r REL; do
    LC_ALL=C grep -lE '\{\{[A-Z_]+\}\}' "$DEST/$REL" 2>/dev/null || true
  done)"
if [ -n "$LEFTOVER" ]; then
  echo "!! Placeholders left unsubstituted in:" >&2
  printf '%s\n' "$LEFTOVER" | sed 's/^/   /' >&2
  exit 1
fi

if [ "$WITH_PROJECT_LOCATION" = "yes" ]; then
  mkdir -p "$PROJECT_ROOT"
fi

# One name per line; the hook's --add-network appends to the same file.
if [ -n "$MAIN_NETWORKS_GIVEN" ]; then
  RENDERED_NETWORKS="$MAIN_NETWORKS_FILE.installing-$STAMP"
  {
    echo "# Main lines: downloads on these networks need no question (guides/core/network-downloads.md)."
    printf '%s\n' "$MAIN_NETWORKS" | tr ',' '\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | { grep -v '^$' || true; }
  } > "$RENDERED_NETWORKS"
  if [ -e "$MAIN_NETWORKS_FILE" ] && cmp -s "$RENDERED_NETWORKS" "$MAIN_NETWORKS_FILE"; then
    rm -f "$RENDERED_NETWORKS"
    echo "    unchanged  $MAIN_NETWORKS_FILE"
  else
    if [ -e "$MAIN_NETWORKS_FILE" ]; then
      cp -p "$MAIN_NETWORKS_FILE" "$MAIN_NETWORKS_FILE.backup-$STAMP"
      echo "    backed up  $MAIN_NETWORKS_FILE.backup-$STAMP"
    fi
    mv "$RENDERED_NETWORKS" "$MAIN_NETWORKS_FILE"
    echo "    installed  $MAIN_NETWORKS_FILE"
  fi
fi

# ------------------------------------------------------------------ launcher

if [ "$WITH_LAUNCHER" = "yes" ]; then
  mkdir -p "$DEST/bin"
  # lsp-setup sets up LSP plugins and servers for the project runclaude opens;
  # ask-llm and ask-llm-web hand simple text tasks to other models; ollama-pick
  # finds the local model that fits this machine.
  for BIN in runclaude lsp-setup ask-llm ask-llm-web ollama-pick; do
    if [ -e "$DEST/bin/$BIN" ] && ! cmp -s "$SRC_DIR/.claude/bin/$BIN" "$DEST/bin/$BIN"; then
      cp -p "$DEST/bin/$BIN" "$DEST/bin/$BIN.backup-$STAMP"
      echo "    backed up  $DEST/bin/$BIN.backup-$STAMP"
    fi
    cp -p "$SRC_DIR/.claude/bin/$BIN" "$DEST/bin/$BIN"
    chmod +x "$DEST/bin/$BIN"
    echo "    installed  $DEST/bin/$BIN"
  done
  # The function, not a bare PATH entry: it re-sources the memsearch venv in
  # the calling shell after the launcher exits, which a subprocess cannot do.
  RC_MARKER="# >>> claude rules pack (runclaude) >>>"
  RC_BLOCK="$(cat <<SHELLFN
$RC_MARKER
export CLAUDE_ROOT="$PROJECT_ROOT"
runclaude () {
  "$DEST/bin/runclaude" "\$@"
  local rc=\$?
  [ -f "$DEST/.venv/bin/activate" ] && source "$DEST/.venv/bin/activate"
  return \$rc
}
# <<< claude rules pack (runclaude) <<<
SHELLFN
)"
  case "${SHELL:-}" in
    */zsh) SHELL_RC="$HOME/.zshrc" ;;
    */bash) SHELL_RC="$HOME/.bashrc" ;;
    *) SHELL_RC="$HOME/.profile" ;;
  esac

  if grep -qF "$RC_MARKER" "$SHELL_RC" 2>/dev/null; then
    echo "    already wired  $SHELL_RC"
  else
    ANSWER="$(ask_change "Add CLAUDE_ROOT and the runclaude function to $SHELL_RC?")"
    case "$ANSWER" in
      [Nn]*)
        echo
        echo "    Add this to your shell rc yourself:"
        printf '%s\n' "$RC_BLOCK" | sed 's/^/      /'
        ;;
      *)
        [ -e "$SHELL_RC" ] && cp -p "$SHELL_RC" "$SHELL_RC.backup-$STAMP"
        printf '\n%s\n' "$RC_BLOCK" >> "$SHELL_RC"
        echo "    wired  $SHELL_RC  (open a new shell, or: source $SHELL_RC)"
        ;;
    esac
  fi
fi

# -------------------------------------------------------------------- plugins

# The marketplaces this pack expects, one per line: "<source>[ <plugin>...]".
# A line with no plugin names installs every plugin the marketplace lists, so an
# upstream split does not need a change here; a line with names installs only
# those, for a marketplace that publishes far more than the pack uses.
#   caveman       terse reply style; off on the newest models, "ultra" on 5.5
#                 and older ones (hooks/follow-model.py)
#   context-mode  sandboxed search/execute tools that keep raw bytes out of context
#   drywall       duplicate-code detection
#   ecc           a large agent/skill/hook collection
#   memsearch     searchable session memory, one database per project
#   claude-plugins-official  Anthropic's marketplace, named plugins only:
#     review and workflow  code-review pr-review-toolkit code-simplifier
#                          feature-dev commit-commands superpowers frontend-design
#     security             security-guidance
#     Claude setup         claude-code-setup claude-md-management plugin-dev
#                          skill-creator
#     MCP and LSP tools    context7 github playwright typescript-lsp csharp-lsp
PLUGIN_SOURCES="JuliusBrussee/caveman
mksglu/context-mode
nikhaldi/drywall
https://github.com/affaan-m/ECC.git
zilliztech/memsearch
anthropics/claude-plugins-official code-review pr-review-toolkit code-simplifier feature-dev commit-commands superpowers frontend-design security-guidance claude-code-setup claude-md-management plugin-dev skill-creator context7 github playwright typescript-lsp csharp-lsp"
# Installed but left off: together about 48K tokens of context in every session,
# and rarely used. Turned on per project when a task needs one (ADR-0024). The
# CLAUDE.md template lists them; tools/check-values.sh keeps the two in step.
PLUGINS_OFF="ecc drywall frontend-design commit-commands claude-code-setup claude-md-management plugin-dev skill-creator"

# Language servers for the LSP plugins above, plus the plugin and server for
# each language found under the projects root (ADR-0018). One helper does both
# here and in runclaude.
LSP_SETUP="$SRC_DIR/.claude/bin/lsp-setup"
# The llm CLI behind ask-llm, with its provider plugins (Gemini, Ollama, OpenRouter;
# OpenAI is built in).
LLM_VERSION="0.38"
LLM_PLUGINS="llm-gemini==0.38.1 llm-ollama==0.20.0 llm-openrouter==0.7.1"
LSP_DEFAULT_LANGS="typescript csharp"

if [ -z "$WITH_PLUGINS" ]; then
  if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    WITH_PLUGINS=no
  else
    echo
    echo "Plugin set: caveman, context-mode, drywall, ecc, memsearch, and 17 plugins"
    echo "from Anthropic's official marketplace (review, security, Claude setup, MCP"
    echo "and LSP tools). The installer adds each marketplace, installs the latest"
    echo "version of the listed plugins, and turns on auto-update so later versions"
    echo "arrive by themselves. ECC and seven rarely used plugins stay off until a"
    echo "project turns them on; the rest are enabled."
    ANSWER="$(ask 'Install them?' 'yes')"
    case "$ANSWER" in [Nn]*) WITH_PLUGINS=no ;; *) WITH_PLUGINS=yes ;; esac
  fi
fi

# The question half of offer_install: say what is missing and why, and return
# zero when it may be installed.
confirm_install() { # confirm_install <tool> <why> <how>
  local tool="$1"
  local why="$2"
  local how="$3"
  echo
  echo "$tool is not installed. $why"
  if [ "$INSTALL_DEPS" = "no" ]; then
    echo "    Install it with: $how"
    return 1
  fi
  local answer="no"
  if [ "$INSTALL_DEPS" = "yes" ]; then
    answer=yes
  elif [ -z "$ASSUME_YES" ] && [ -t 0 ]; then
    echo "    Would run: $how"
    answer="$(ask "Install $tool now?" 'yes')"
  fi
  case "$answer" in
    [Yy]*) return 0 ;;
    *) echo "    Skipped. Install it with: $how"; return 1 ;;
  esac
}

# A tool this installer needs is missing: say what it is for, offer to install
# it, and on a no return non-zero so the caller can skip its step. --install-deps
# answers yes for every one of these, --no-deps answers no.
offer_install() { # offer_install <tool> <why> <how> [package]
  local tool="$1"
  local why="$2"
  local how="$3"
  local package="${4:-$1}"
  command -v "$tool" >/dev/null 2>&1 && return 0
  confirm_install "$tool" "$why" "$how" || return 1
  case "$tool" in
    claude) curl -fsSL https://claude.ai/install.sh | bash ;;
    *) pkg_install "$package" || return 1 ;;
  esac
  hash -r
  command -v "$tool" >/dev/null 2>&1
}

INSTALLED_PLUGIN_IDS=""
if [ "$WITH_PLUGINS" = "yes" ]; then
  if ! offer_install "$PYTHON" \
       "The plugin step reads the marketplace catalogs (JSON) with it, and merges settings.json instead of overwriting it." \
       "$(pkg_install_cmd python3)"; then
    echo "!! Skipping plugins: no $PYTHON." >&2
    WITH_PLUGINS=no
  elif ! offer_install claude \
       "It is what adds a marketplace and installs a plugin." \
       "curl -fsSL https://claude.ai/install.sh | bash"; then
    echo "!! Skipping plugins: no claude CLI. After installing it, re-run:" >&2
    echo "   ./install.sh --with-plugins --no-statusline --no-launcher -y" >&2
    WITH_PLUGINS=no
  fi
fi

if [ "$WITH_PLUGINS" = "yes" ]; then
  echo
  while IFS= read -r LINE; do
    [ -n "$LINE" ] || continue
    SOURCE="${LINE%% *}"
    if claude plugin marketplace add "$SOURCE" >/dev/null 2>&1; then
      echo "    marketplace added    $SOURCE"
    else
      echo "    marketplace present  $SOURCE"
    fi
  done <<PLUGIN_SOURCE_LIST
$PLUGIN_SOURCES
PLUGIN_SOURCE_LIST

  # Pull the newest catalogs before reading them, so "latest" means latest.
  claude plugin marketplace update >/dev/null 2>&1 || true

  # Resolve each source to the local marketplace name Claude gave it, then list
  # the plugins that marketplace publishes, or only the named ones when the line
  # names any. Output is "<plugin>@<marketplace>".
  PLUGIN_IDS="$(PLUGIN_SOURCES="$PLUGIN_SOURCES" CLAUDE_DEST="$DEST" "$PYTHON" <<'PY'
import json, os, pathlib, sys

dest = pathlib.Path(os.environ["CLAUDE_DEST"])
wanted = [s.split() for s in os.environ["PLUGIN_SOURCES"].splitlines() if s.strip()]


def keys(text):
    """Comparable forms of a marketplace source: owner/repo, url, bare name."""
    text = text.strip().rstrip("/")
    if text.endswith(".git"):
        text = text[: -len(".git")]
    parts = text.split("/")
    return {text.lower(), "/".join(parts[-2:]).lower(), parts[-1].lower()}


try:
    known = json.loads((dest / "plugins" / "known_marketplaces.json").read_text())
except Exception:
    known = {}

for source, *only in wanted:
    target = keys(source)
    for name, entry in known.items():
        spec = entry.get("source", {})
        found = keys(spec.get("repo") or spec.get("url") or name) | keys(name)
        if not (target & found):
            continue
        catalog = pathlib.Path(
            entry.get("installLocation") or dest / "plugins" / "marketplaces" / name
        ) / ".claude-plugin" / "marketplace.json"
        try:
            plugins = json.loads(catalog.read_text()).get("plugins", [])
        except Exception:
            plugins = []
        published = set()
        for plugin in plugins:
            plugin_name = plugin.get("name") if isinstance(plugin, dict) else plugin
            if plugin_name and (not only or plugin_name in only):
                published.add(plugin_name)
                print(f"{plugin_name}@{name}")
        for missing in [p for p in only if p not in published]:
            print(f"!! {name} does not publish {missing}; skipped", file=sys.stderr)
        break
    else:
        print(f"!! no marketplace found for {source}; skipped", file=sys.stderr)
PY
)"

  if [ -z "$PLUGIN_IDS" ]; then
    echo "!! No marketplace catalogs found; nothing installed." >&2
  fi

  # The on/off settings the person already has, read before `claude plugin
  # install` writes its own: the settings merge below keeps them (ADR-0002).
  PRESET_PLUGINS="$("$PYTHON" - "$DEST/settings.json" <<'PY'
import json, sys
try:
    with open(sys.argv[1]) as fh:
        print(json.dumps(json.load(fh).get("enabledPlugins", {})))
except (OSError, ValueError, AttributeError):  # missing or malformed: the merge reports it
    print("{}")
PY
)"

  while IFS= read -r PLUGIN_ID; do
    [ -n "$PLUGIN_ID" ] || continue
    if claude plugin install "$PLUGIN_ID" >/dev/null 2>&1; then
      echo "    installed  $PLUGIN_ID"
    else
      echo "    present    $PLUGIN_ID"
    fi
    INSTALLED_PLUGIN_IDS="$INSTALLED_PLUGIN_IDS$PLUGIN_ID
"
  done <<PLUGIN_ID_LIST
$PLUGIN_IDS
PLUGIN_ID_LIST

  # Plugins that need one more step before they work (seen on a Windows install).
  if printf '%s' "$INSTALLED_PLUGIN_IDS" | grep -q '^github@' && [ -z "${GITHUB_PERSONAL_ACCESS_TOKEN:-}" ]; then
    echo "    github: its MCP server sends GITHUB_PERSONAL_ACCESS_TOKEN, which this shell does not set;"
    echo "            without a GitHub token there it fails with \"Authorization header is badly formatted\"."
  fi
  if [ "$OS_KIND" = "windows" ] && printf '%s' "$INSTALLED_PLUGIN_IDS" | grep -q '^memsearch@' \
     && ! command -v memsearch >/dev/null 2>&1; then
    echo "    memsearch: also run: python -m pip install --user memsearch"
  fi

  # ECC ships hooks that stop and question edits mid-flow. They are useful on a
  # shared codebase and tiring on your own, so the ids are asked for rather than
  # assumed; an empty answer leaves every ECC hook active.
  ECC_DISABLED_HOOKS=""
  case "$INSTALLED_PLUGIN_IDS" in
    *ecc@*)
      DEFAULT_ECC_HOOKS="pre:edit-write:gateguard-fact-force,pre:read-write:gateguard-fact-force,pre:bash:gateguard-fact-force"
      if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
        ECC_DISABLED_HOOKS=""
      else
        echo
        echo "ECC's gateguard hooks interrupt before an edit, a read/write and a shell"
        echo "command to demand a cited fact first. On a solo machine that is mostly a"
        echo "nag: every third action stops for a confirmation you always give."
        echo "Listing their ids in ECC_DISABLED_HOOKS turns those three off and leaves"
        echo "the rest of ECC alone. Empty answer keeps all hooks."
        ECC_DISABLED_HOOKS="$(ask 'ECC_DISABLED_HOOKS' "$DEFAULT_ECC_HOOKS")"
      fi
      ;;
  esac

  # Record the result in settings.json: turn each plugin on or off, turn on
  # auto-update for each marketplace, and set the two environment values the set
  # expects.
  SETTINGS="$DEST/settings.json"
  # One backup per run, taken before the first change: a later step must not
  # overwrite it with an already-merged copy.
  if [ -e "$SETTINGS" ] && [ ! -e "$SETTINGS.backup-$STAMP" ]; then
    cp -p "$SETTINGS" "$SETTINGS.backup-$STAMP"
    echo "    backed up  $SETTINGS.backup-$STAMP"
  fi
  PLUGIN_IDS="$INSTALLED_PLUGIN_IDS" PLUGIN_SOURCES="$PLUGIN_SOURCES" \
  PLUGINS_OFF="$PLUGINS_OFF" PRESET_PLUGINS="$PRESET_PLUGINS" \
  ECC_DISABLED_HOOKS="$ECC_DISABLED_HOOKS" CLAUDE_DEST="$DEST" \
  "$PYTHON" - "$SETTINGS" <<'PY'
import json, os, pathlib, sys

path = sys.argv[1]
try:
    with open(path) as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise ValueError("settings.json is not an object")
except FileNotFoundError:
    data = {}
except Exception as exc:                          # malformed file: leave it alone
    print(f"!! {path}: {exc}; enable the plugins by hand", file=sys.stderr)
    raise SystemExit(0)

ids = [i.strip() for i in os.environ["PLUGIN_IDS"].splitlines() if i.strip()]
enabled = data.setdefault("enabledPlugins", {})
preset = json.loads(os.environ["PRESET_PLUGINS"])
off = set(os.environ["PLUGINS_OFF"].split())
for plugin_id in ids:
    if plugin_id in preset:                      # the person's choice stands
        enabled[plugin_id] = preset[plugin_id]
    else:
        enabled[plugin_id] = plugin_id.split("@", 1)[0] not in off
turned_on = sum(1 for i in ids if enabled[i] is True)

# autoUpdate lives in settings, not in the CLI, so it is written here.
dest = pathlib.Path(os.environ["CLAUDE_DEST"])
try:
    known = json.loads((dest / "plugins" / "known_marketplaces.json").read_text())
except Exception:
    known = {}
markets = data.setdefault("extraKnownMarketplaces", {})
for plugin_id in ids:
    name = plugin_id.split("@", 1)[1]
    if name == "claude-plugins-official" or name not in known:
        continue                                  # shipped with Claude Code
    entry = markets.setdefault(name, {})
    entry["source"] = known[name].get("source", entry.get("source"))
    entry["autoUpdate"] = True

env = data.setdefault("env", {})
if any(i.startswith("caveman@") for i in ids):
    # Off by default; hooks/follow-model.py turns "ultra" on for 5.5 and older models.
    env["CAVEMAN_DEFAULT_MODE"] = "off"
hooks = os.environ.get("ECC_DISABLED_HOOKS", "").strip()
if hooks:
    env["ECC_DISABLED_HOOKS"] = hooks

with open(path, "w") as fh:
    json.dump(data, fh, indent=2)
    fh.write("\n")
print(f"    {turned_on} of {len(ids)} plugin(s) on, the rest off; auto-update on, in {path}")
PY

  # An LSP plugin only names its language server; the program is installed on
  # its own, and without it the LSP tool cannot start (guides/tools/lsp-servers.md).
  # Asked like any missing tool: --install-deps installs, --no-deps prints.
  LSP_ANSWER=ask
  if [ "$INSTALL_DEPS" = "yes" ]; then
    LSP_ANSWER=yes
  elif [ "$INSTALL_DEPS" = "no" ] || [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    LSP_ANSWER=no
  fi
  LSP_ARGS=(ensure --answer "$LSP_ANSWER")
  # A default language counts only when the catalog step above installed its
  # plugin, so a plugin left out on purpose is not installed behind its back.
  for LANG_NAME in $LSP_DEFAULT_LANGS; do
    case "$INSTALLED_PLUGIN_IDS" in
      *"$LANG_NAME-lsp@"*) LSP_ARGS+=(--lang "$LANG_NAME") ;;
    esac
  done
  if [ -d "$PROJECT_ROOT" ]; then
    for PROJECT in "$PROJECT_ROOT"/*/; do
      [ -d "$PROJECT" ] && LSP_ARGS+=(--detect "${PROJECT%/}")
    done
  fi
  if [ "$OS_KIND" = "windows" ]; then
    # lsp-setup links servers into ~/.local/bin and has not been run on Windows.
    echo "!! LSP servers are not set up on $OS_NAME; install them by hand as README.md," >&2
    echo "   \"Windows (Git Bash) and no-admin installs\", says. Until then code lookups fall back to grep." >&2
  else
    # The helper reads plugin state from CLAUDE_CONFIG_DIR, so point it at $DEST.
    CLAUDE_CONFIG_DIR="$DEST" python3 -I "$LSP_SETUP" "${LSP_ARGS[@]}" \
      || echo "!! Some LSP servers are missing; code lookups there fall back to grep." >&2
  fi
fi

# ---------------------------------------------------------------------- ask-llm

if [ "$WITH_LAUNCHER" = "yes" ] && [ "$WITH_OTHER_MODELS" = "yes" ]; then
  # ask-llm calls Gemini, OpenRouter, OpenAI and a local Ollama model through
  # the llm CLI. llm and its plugins are pinned so a new release cannot change what
  # the step installs. It runs here, after confirm_install is defined.
  if ! command -v llm >/dev/null 2>&1; then
    LLM_INSTALL=(uv tool install "llm==$LLM_VERSION")
    for LLM_PLUGIN in $LLM_PLUGINS; do
      LLM_INSTALL+=(--with "$LLM_PLUGIN")
    done
    if confirm_install llm \
         "ask-llm hands simple text tasks to Gemini, OpenRouter, OpenAI or a local Ollama model through it." \
         "${LLM_INSTALL[*]}"; then
      if ! command -v uv >/dev/null 2>&1; then
        echo "!! No uv, so llm is not installed. Install uv, then: ${LLM_INSTALL[*]}" >&2
      elif "${LLM_INSTALL[@]}"; then
        echo "    Then set the keys you have: llm keys set gemini | openrouter | openai"
      else
        echo "!! llm install failed; ask-llm works once it is in place." >&2
      fi
    fi
  fi
  # A local model for ask-llm --private, sized to this machine's GPU and disk from
  # ollama.com's live list. Only asked at a terminal: a model is gigabytes, so -y
  # and runs without a terminal only print the command.
  # The bins are copied only on macOS and Linux (see the launcher step).
  if [ "$OS_KIND" != "other" ] && [ -x "$DEST/bin/ollama-pick" ] \
     && command -v ollama >/dev/null 2>&1; then
    echo
    if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
      echo "    Pick a local model for ask-llm --private later with: $DEST/bin/ollama-pick"
    elif "$DEST/bin/ollama-pick" --top 3; then
      MODEL_CHOICE="$(ask 'Local model to install (empty to skip)' '')"
      if [ -n "$MODEL_CHOICE" ]; then
        "$DEST/bin/ollama-pick" --install "$MODEL_CHOICE" \
          || echo "!! Model not installed; try again with: $DEST/bin/ollama-pick --install $MODEL_CHOICE" >&2
      fi
    else
      echo "!! ollama-pick could not list models; run it again later: $DEST/bin/ollama-pick" >&2
    fi
  fi
fi

# ------------------------------------------------------- security-audit skill

# Cloudflare's security-audit skill has no plugin marketplace; its upstream
# install path is the skills CLI (npm package "skills"). The CLI is pinned so a
# new release cannot change what this step does, and it runs with a throwaway
# HOME and config folder so it touches nothing of yours: the result is compared
# with the installed copy, which is backed up as a tar file outside skills/
# (a second copy inside skills/ would load as a duplicate skill) and replaced.
SKILLS_CLI_VERSION="1.7.2"
SECURITY_AUDIT_SOURCE="https://github.com/cloudflare/security-audit-skill"
SECURITY_AUDIT_SKILL="security-audit"

if [ -z "$WITH_SECURITY_AUDIT" ]; then
  if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    WITH_SECURITY_AUDIT=no
  else
    echo
    echo "Security-audit skill: Cloudflare's $SECURITY_AUDIT_SKILL skill, installed into"
    echo "$DEST/skills/ with npx skills@$SKILLS_CLI_VERSION (telemetry off). It gives"
    echo "security guidance by default and runs a full audit only when asked."
    ANSWER="$(ask 'Install it?' 'yes')"
    case "$ANSWER" in [Nn]*) WITH_SECURITY_AUDIT=no ;; *) WITH_SECURITY_AUDIT=yes ;; esac
  fi
fi

if [ "$WITH_SECURITY_AUDIT" = "yes" ]; then
  if ! offer_install npx \
       "The skills CLI that installs the $SECURITY_AUDIT_SKILL skill runs through it." \
       "$(pkg_install_cmd npm)" npm; then
    echo "!! Skipping the $SECURITY_AUDIT_SKILL skill: no npx." >&2
    WITH_SECURITY_AUDIT=no
  fi
fi

if [ "$WITH_SECURITY_AUDIT" = "yes" ]; then
  echo
  SKILL_TMP="$(mktemp -d)"
  STAGED=""
  # set -e can stop the step part-way (a failed copy, a full disk): remove the
  # temp folder and any half-copied skill then, not only on success.
  trap 'rm -rf "$SKILL_TMP" ${STAGED:+"$STAGED"}' EXIT
  # Read the cache path before the command line below swaps HOME.
  NPM_CACHE="$(npm config get cache 2>/dev/null || true)"
  [ -n "$NPM_CACHE" ] || NPM_CACHE="$HOME/.npm"
  if HOME="$SKILL_TMP/home" CLAUDE_CONFIG_DIR="$SKILL_TMP/claude" \
       npm_config_cache="$NPM_CACHE" DISABLE_TELEMETRY=1 DO_NOT_TRACK=1 \
       npx --yes "skills@$SKILLS_CLI_VERSION" add "$SECURITY_AUDIT_SOURCE" \
       --skill "$SECURITY_AUDIT_SKILL" --global --agent claude-code --yes --copy \
       </dev/null >"$SKILL_TMP/cli.log" 2>&1 \
     && [ -f "$SKILL_TMP/claude/skills/$SECURITY_AUDIT_SKILL/SKILL.md" ]; then
    SKILL_DIR="$DEST/skills/$SECURITY_AUDIT_SKILL"
    NEW_SKILL="$SKILL_TMP/claude/skills/$SECURITY_AUDIT_SKILL"
    if [ -L "$SKILL_DIR" ]; then
      # Someone else's install (the skills CLI links by default). Replacing it
      # would change their setup, and a tar of a link backs up nothing.
      echo "!! $SKILL_DIR is a symlink to $(readlink "$SKILL_DIR"); left alone." >&2
      echo "   Remove the link and re-run to install the pack's copy." >&2
    elif [ -d "$SKILL_DIR" ] && diff -r -q "$SKILL_DIR" "$NEW_SKILL" >/dev/null 2>&1; then
      echo "    unchanged  $SKILL_DIR"
    else
      # Copy next to the target first, so a failed copy leaves the old skill
      # in place; the swap is then a rename on the same file system.
      mkdir -p "$DEST/skills" "$DEST/skill-backups"
      STAGED="$DEST/skill-backups/$SECURITY_AUDIT_SKILL.new-$STAMP"
      cp -R "$NEW_SKILL" "$STAGED"
      # The old copy is moved aside, not deleted, until the new one is in
      # place: if that rename fails, the old copy goes back.
      OLD_SKILL=""
      if [ -e "$SKILL_DIR" ]; then
        tar -cf "$DEST/skill-backups/$SECURITY_AUDIT_SKILL.tar.backup-$STAMP" \
          -C "$DEST/skills" "$SECURITY_AUDIT_SKILL"
        echo "    backed up  $DEST/skill-backups/$SECURITY_AUDIT_SKILL.tar.backup-$STAMP"
        OLD_SKILL="$DEST/skill-backups/$SECURITY_AUDIT_SKILL.old-$STAMP"
        mv "$SKILL_DIR" "$OLD_SKILL"
      fi
      if ! mv "$STAGED" "$SKILL_DIR"; then
        if [ -n "$OLD_SKILL" ] && mv "$OLD_SKILL" "$SKILL_DIR"; then
          echo "!! Could not move the new $SECURITY_AUDIT_SKILL into place; the old copy is restored." >&2
        elif [ -n "$OLD_SKILL" ]; then
          echo "!! Could not move the new $SECURITY_AUDIT_SKILL into place, nor the old copy back; it is in $OLD_SKILL." >&2
        else
          echo "!! Could not move $SECURITY_AUDIT_SKILL into $SKILL_DIR." >&2
        fi
        exit 1
      fi
      STAGED=""
      [ -z "$OLD_SKILL" ] || rm -rf "$OLD_SKILL"
      echo "    installed  $SKILL_DIR"
    fi
  else
    echo "!! The skills CLI did not install $SECURITY_AUDIT_SKILL; its output:" >&2
    sed 's/^/   /' "$SKILL_TMP/cli.log" >&2
  fi
  rm -rf "$SKILL_TMP"
  trap - EXIT
fi

# ----------------------------------------------------------------- statusline

# What the statusline reads, and what each tool buys. Everything degrades: with
# none of them installed it still prints the directory, model and context.
#   jq       parses Claude's JSON properly. Without it a slower grep/sed
#            fallback runs and the context bar and cost figures are skipped.
#   git      branch name and the +added/-deleted counts for the working tree.
#   ccusage  the "Xh Ym until reset" block and its cost/token estimate. This is
#            the only figure Claude Code does not provide itself. npm package.
#   perl     only a fallback for bounding how long ccusage may take, when
#            coreutils timeout is absent.
statusline_dep_report() {
  MISSING_DEPS=""
  command -v jq >/dev/null 2>&1 || MISSING_DEPS="$MISSING_DEPS jq"
  command -v git >/dev/null 2>&1 || MISSING_DEPS="$MISSING_DEPS git"
  command -v ccusage >/dev/null 2>&1 || MISSING_CCUSAGE=yes
  command -v timeout >/dev/null 2>&1 || command -v perl >/dev/null 2>&1 || MISSING_DEPS="$MISSING_DEPS perl"
}

if [ -z "$WITH_STATUSLINE" ]; then
  if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
    WITH_STATUSLINE=no
  else
    echo
    echo "The statusline shows directory, git branch and diff counts, model, context"
    echo "remaining, session cost and burn rate under your prompt."
    ANSWER="$(ask 'Install the statusline?' 'yes')"
    case "$ANSWER" in [Nn]*) WITH_STATUSLINE=no ;; *) WITH_STATUSLINE=yes ;; esac
  fi
fi

if [ "$WITH_STATUSLINE" = "yes" ]; then
  case "$OS_KIND" in
    macos|linux|windows) STATUSLINE_SRC="$SRC_DIR/.claude/statusline.sh" ;;
    *) STATUSLINE_SRC="" ;;
  esac
  # Windows runs the command with its own path rules, so bash is named (ADR-0026).
  STATUSLINE_CMD="$DEST/statusline.sh"
  [ "$OS_KIND" = "windows" ] && STATUSLINE_CMD="bash \"$DEST/statusline.sh\""

  if [ -z "$STATUSLINE_SRC" ]; then
    echo "!! No statusline build for $OS_NAME; skipping." >&2
  else
    if [ -e "$DEST/statusline.sh" ] && ! cmp -s "$STATUSLINE_SRC" "$DEST/statusline.sh"; then
      cp -p "$DEST/statusline.sh" "$DEST/statusline.sh.backup-$STAMP"
      echo "    backed up  $DEST/statusline.sh.backup-$STAMP"
    fi
    cp -p "$STATUSLINE_SRC" "$DEST/statusline.sh"
    chmod +x "$DEST/statusline.sh"
    echo "    installed  $DEST/statusline.sh"

    MISSING_DEPS=""; MISSING_CCUSAGE=""
    statusline_dep_report
    if [ -n "$MISSING_DEPS" ] || [ -n "$MISSING_CCUSAGE" ]; then
      echo
      echo "    Statusline tools not found on this machine:"
      case "$MISSING_DEPS" in *jq*) echo "      jq       parses Claude's JSON; without it the context bar and costs are skipped" ;; esac
      case "$MISSING_DEPS" in *git*) echo "      git      branch name and +added/-deleted counts" ;; esac
      case "$MISSING_DEPS" in *perl*) echo "      perl     bounds how long ccusage may run (no coreutils timeout here)" ;; esac
      [ -n "$MISSING_CCUSAGE" ] && echo "      ccusage  the 'until reset' block with its cost/token estimate (npm install -g ccusage)"
      echo "    Everything else still works without them."
    fi

    if [ -n "$MISSING_DEPS" ] && [ "$INSTALL_DEPS" != "no" ]; then
      DO_DEPS="$INSTALL_DEPS"
      if [ -z "$DO_DEPS" ]; then
        if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
          DO_DEPS=no
        else
          ANSWER="$(ask "Install$MISSING_DEPS with $PKG_MANAGER?" 'yes')"
          case "$ANSWER" in [Nn]*) DO_DEPS=no ;; *) DO_DEPS=yes ;; esac
        fi
      fi
      if [ "$DO_DEPS" = "yes" ]; then
        pkg_install $MISSING_DEPS || true
      fi
    fi

    # ccusage is an npm package, so a machine without npm needs that first.
    if [ -n "$MISSING_CCUSAGE" ] && [ "$INSTALL_DEPS" != "no" ]; then
      offer_install npm \
        "ccusage, which prints the 'until reset' block with its cost and token estimate, is an npm package." \
        "$(pkg_install_cmd npm)" npm || true
    fi

    if [ -n "$MISSING_CCUSAGE" ] && [ "$INSTALL_DEPS" != "no" ] && command -v npm >/dev/null 2>&1; then
      DO_CCUSAGE="$INSTALL_DEPS"
      if [ -z "$DO_CCUSAGE" ]; then
        if [ -n "$ASSUME_YES" ] || [ ! -t 0 ]; then
          DO_CCUSAGE=no
        else
          ANSWER="$(ask 'Install ccusage globally with npm?' 'no')"
          case "$ANSWER" in [Yy]*) DO_CCUSAGE=yes ;; *) DO_CCUSAGE=no ;; esac
        fi
      fi
      [ "$DO_CCUSAGE" = "yes" ] && npm install -g ccusage
    fi

    # Register it in settings.json, keeping whatever else is in there.
    SETTINGS="$DEST/settings.json"
    if command -v "$PYTHON" >/dev/null 2>&1; then
      if [ -e "$SETTINGS" ] && [ ! -e "$SETTINGS.backup-$STAMP" ]; then
        cp -p "$SETTINGS" "$SETTINGS.backup-$STAMP"
        echo "    backed up  $SETTINGS.backup-$STAMP"
      fi
      STATUSLINE_CMD="$STATUSLINE_CMD" "$PYTHON" - "$SETTINGS" <<'PY'
import json, os, sys
path = sys.argv[1]
try:
    with open(path) as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise ValueError("settings.json is not an object")
except FileNotFoundError:
    data = {}
except Exception as exc:                      # malformed file: leave it alone
    print(f"!! {path}: {exc}; add statusLine by hand", file=sys.stderr)
    raise SystemExit(0)
data["statusLine"] = {"type": "command", "command": os.environ["STATUSLINE_CMD"], "padding": 0}
with open(path, "w") as fh:
    json.dump(data, fh, indent=2)
    fh.write("\n")
print(f"    registered statusLine in {path}")
PY
    else
      echo "!! $PYTHON not found; add this to $SETTINGS by hand:" >&2
      echo '   "statusLine": { "type": "command", "command": "'"${STATUSLINE_CMD//\"/\\\"}"'" }' >&2
    fi
  fi
fi

# ------------------------------------------------------------ base settings

# Defaults a fresh machine otherwise has to be told by hand. Each one is only
# written if settings.json does not already carry it, so your own choices win.
#   includeCoAuthoredBy=false  stops Claude Code adding a Co-Authored-By trailer
#                              to commits, which the rules forbid anyway
#   effortLevel                how hard the model works by default
#   theme                      terminal colours
#   subagentPromptCacheTtl     keeps subagent and background prompt caches warm
#                              for an hour instead of 5 minutes, so an agent
#                              that sits idle does not re-pay its whole history
#                              (ignored while a subscription is in overage)
#   env.CLAUDE_CODE_AUTO_COMPACT_WINDOW
#                              every request re-reads the whole conversation;
#                              compacting at this many tokens keeps that bounded
# README.md and guides/tools/subagents.md quote these two values; change
# them there too. tools/check-values.sh fails when they drift.
SUBAGENT_CACHE_TTL="1h"
AUTO_COMPACT_WINDOW="250000"
if command -v "$PYTHON" >/dev/null 2>&1; then
  SETTINGS="$DEST/settings.json"
  if [ -e "$SETTINGS" ] && [ ! -e "$SETTINGS.backup-$STAMP" ]; then
    cp -p "$SETTINGS" "$SETTINGS.backup-$STAMP"
    echo "    backed up  $SETTINGS.backup-$STAMP"
  fi
  SUBAGENT_CACHE_TTL="$SUBAGENT_CACHE_TTL" AUTO_COMPACT_WINDOW="$AUTO_COMPACT_WINDOW" \
    "$PYTHON" - "$SETTINGS" <<'PY'
import json, os, sys

path = sys.argv[1]
try:
    with open(path) as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise ValueError("settings.json is not an object")
except FileNotFoundError:
    data = {}
except Exception as exc:                          # malformed file: leave it alone
    print(f"!! {path}: {exc}; set the defaults by hand", file=sys.stderr)
    raise SystemExit(0)

defaults = {
    "includeCoAuthoredBy": False,
    "effortLevel": "medium",
    "theme": "dark",
    "subagentPromptCacheTtl": os.environ["SUBAGENT_CACHE_TTL"],
}
env_defaults = {
    "CLAUDE_CODE_AUTO_COMPACT_WINDOW": os.environ["AUTO_COMPACT_WINDOW"],
}
# Membership, not setdefault's return value: `False is False` is true, so a
# boolean default would report itself as newly added on every re-run.
added = [key for key in defaults if key not in data]
for key in added:
    data[key] = defaults[key]
env = data.setdefault("env", {})
if not isinstance(env, dict):
    print(f"!! {path}: env is not an object; set "
          + ", ".join(f"{k}={v}" for k, v in env_defaults.items()) + " by hand",
          file=sys.stderr)
    env_defaults = {}
for key, value in env_defaults.items():
    if key not in env:
        env[key] = value
        added.append(f"env.{key}")
if added:
    with open(path, "w") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")
print("    defaults   " + (", ".join(added) if added else "already set"))
PY
fi

# --------------------------------------------------------------------- hooks

# Hooks; two checks block a call: check-agent-brief.py near a usage limit, and
# check-bash-command.py on a download over a hotspot or unknown network.
#   check-agent-brief.py   an Agent brief without Goal:/Files:/Done: lines, so
#                          subagents do not stall on questions while their
#                          cache expires (ADR-0006); blocks a new agent near
#                          the 5-hour or weekly limit the statusline saves
#                          (ADR-0015)
#   check-bash-command.py  a shell command breaking a rule: git add -A,
#                          force push, reset --hard, AI attribution, a piped
#                          gate without pipefail, secrets in the staged diff
#                          (ADR-0009), memsearch below the project root
#                          (ADR-0022); blocks a download on a phone hotspot
#                          or a network not in main-networks.txt (ADR-0023)
#   log-usage.py           PostToolUse on Read|Skill|Agent|Task and
#                          UserPromptSubmit: appends memory, guide, skill and
#                          agent use to append-only logs, to find what is
#                          rarely used and worth grouping or turning off
#                          (ADR-0012)
#   check-lsp-servers.py   SessionStart: an enabled LSP plugin whose language
#                          server is not on PATH or cannot start, with the
#                          setup guide's text (ADR-0013)
#   check-plugin-mention.py UserPromptSubmit: a prompt naming a plugin, skill,
#                          command or agent that is installed but off, one
#                          that is on, or asking for all tools (ADR-0025)
#   follow-model.py        SessionStart and PostModelSwitch: on 5.5 and older
#                          models sends guides/models/5.5-and-older.md and
#                          turns caveman on; turns it off on newer ones
#   check-symbol-search.py a grep, rg, git grep or Grep search for one code
#                          identifier in files whose language server can
#                          start; points to the LSP tool (ADR-0016)
# Each registered command is recorded next to its script, so a re-run (even
# from another path) replaces exactly the entry it wrote before and never
# touches a hook of yours that happens to share a name.
install_hook() { # install_hook <script name> <matcher> <label> [event, default PreToolUse]
  local name="$1"
  local matcher="$2"
  local label="$3"
  local event="${4:-PreToolUse}"
  local HOOK_PATH="$DEST/hooks/$name"
  if [ -e "$HOOK_PATH" ] && ! cmp -s "$SRC_DIR/.claude/hooks/$name" "$HOOK_PATH"; then
    cp -p "$HOOK_PATH" "$HOOK_PATH.backup-$STAMP"
    echo "    backed up  $HOOK_PATH.backup-$STAMP"
  fi
  cp -p "$SRC_DIR/.claude/hooks/$name" "$HOOK_PATH"
  chmod +x "$HOOK_PATH"
  echo "    installed  $HOOK_PATH"

  HOOK_PATH="$HOOK_PATH" HOOK_STATE="$DEST/hooks/${name%.py}.registered" \
    HOOK_MATCHER="$matcher" HOOK_LABEL="$label" HOOK_EVENT="$event" \
    HOOK_PYTHON="$HOOK_PYTHON" OS_KIND="$OS_KIND" "$PYTHON" - "$SETTINGS" <<'PY'
import json, os, shlex, sys

path = sys.argv[1]
script = os.environ["HOOK_PATH"]
# Windows: the form tested there, a C:/ path in double quotes (ADR-0026).
if os.environ["OS_KIND"] == "windows":
    command = f'{os.environ["HOOK_PYTHON"]} "{script}"'
else:
    command = os.environ["HOOK_PYTHON"] + " " + shlex.quote(script)
state = os.environ["HOOK_STATE"]
try:
    with open(state) as fh:
        previous = fh.read().strip()
except FileNotFoundError:
    previous = ""
ours = {command, previous} - {""}
# A plain name list: Claude Code splits it on "|" and matches each name exactly
# (a regex like "^(Agent|Task)$" would skip that path and its tool aliases).
matcher = os.environ["HOOK_MATCHER"]
label = os.environ["HOOK_LABEL"]
event = os.environ["HOOK_EVENT"]
try:
    with open(path) as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise ValueError("settings.json is not an object")
except FileNotFoundError:
    data = {}
except Exception as exc:                          # malformed file: leave it alone
    print(f"!! {path}: {exc}; register {command} by hand", file=sys.stderr)
    raise SystemExit(0)

hooks = data.setdefault("hooks", {})
pre = hooks.setdefault(event, []) if isinstance(hooks, dict) else None
if not isinstance(pre, list):
    print(f"!! {path}: hooks.{event} is not a list; register {command} by hand",
          file=sys.stderr)
    raise SystemExit(0)

def runs_script(command):
    """A command whose last word is this script: one set up by hand, such as
    `python "C:/.../hooks/<name>.py"` on Windows, is replaced, not doubled."""
    try:
        words = shlex.split(command)
    except ValueError:
        return False
    return len(words) > 1 and words[-1] == script

def is_ours(hook):
    command = hook.get("command") if isinstance(hook, dict) else None
    return isinstance(command, str) and (command in ours or runs_script(command))

wanted = {"matcher": matcher, "hooks": [{"type": "command", "command": command}]}
if wanted in pre and sum(
    is_ours(h) for e in pre if isinstance(e, dict) for h in e.get("hooks", []) or []
) == 1:
    print(f"    {label} already registered")
else:
    # Drop the entries this installer wrote before (old path or matcher), add one.
    kept = []
    for entry in pre:
        if isinstance(entry, dict) and isinstance(entry.get("hooks"), list):
            entry = dict(entry, hooks=[h for h in entry["hooks"] if not is_ours(h)])
            if not entry["hooks"]:
                continue
        kept.append(entry)
    kept.append(wanted)
    hooks[event] = kept
    with open(path, "w") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")
    print(f"    registered {label} in {path}")
with open(state, "w") as fh:
    fh.write(command + "\n")
PY
}

if command -v "$PYTHON" >/dev/null 2>&1; then
  mkdir -p "$DEST/hooks"
  SETTINGS="$DEST/settings.json"
  install_hook check-agent-brief.py 'Agent|Task' 'brief hook'
  install_hook check-bash-command.py 'Bash' 'bash command hook'
  install_hook log-usage.py 'Read|Skill|Agent|Task' 'usage log' PostToolUse
  install_hook log-usage.py '' 'usage log (slash commands)' UserPromptSubmit
  install_hook check-lsp-servers.py '' 'LSP server check' SessionStart
  install_hook check-symbol-search.py 'Bash|Grep' 'symbol search hook'
  install_hook check-plugin-mention.py '' 'plugin mention hook' UserPromptSubmit
  install_hook follow-model.py '' 'model rules hook' SessionStart
  install_hook follow-model.py '' 'model rules hook (model switch)' PostModelSwitch
else
  echo "!! $PYTHON not found; skipping the hooks" >&2
fi

# settings.json is backed up before the merges above, which may change nothing;
# a backup identical to the result only adds clutter.
if [ -e "$DEST/settings.json.backup-$STAMP" ] && cmp -s "$DEST/settings.json.backup-$STAMP" "$DEST/settings.json"; then
  rm -f "$DEST/settings.json.backup-$STAMP"
  echo "    settings.json unchanged, its backup removed"
fi

# ------------------------------------------------------------ authentication

# Installing the CLI is not the same as being signed in, and the first session
# on a fresh machine otherwise stops at a login screen with the work half done.
if command -v claude >/dev/null 2>&1; then
  if claude auth status --json 2>/dev/null | grep -q '"loggedIn": *true'; then
    echo "    claude     signed in"
  else
    echo
    echo "Claude Code is installed but not signed in. Plugins and rules are in"
    echo "place; the first session will stop at a login prompt without this."
    ANSWER="$(ask_change 'Run claude auth login now?')"
    case "$ANSWER" in
      [Nn]*) echo "    Sign in later with: claude auth login" ;;
      *) claude auth login || echo "!! Login did not complete; run: claude auth login" >&2 ;;
    esac
  fi
fi

if command -v gh >/dev/null 2>&1; then
  if gh auth status >/dev/null 2>&1; then
    echo "    gh         signed in"
  else
    echo
    echo "gh is installed but not signed in. Without it Claude cannot open a pull"
    echo "request, read an issue or clone a private repository on your behalf."
    ANSWER="$(ask_change 'Run gh auth login now?')"
    case "$ANSWER" in
      [Nn]*) echo "    Sign in later with: gh auth login" ;;
      *) gh auth login || echo "!! Login did not complete; run: gh auth login" >&2 ;;
    esac
  fi
fi

# ------------------------------------------------------------ git identity

CURRENT_GIT_NAME="$(git config --global user.name 2>/dev/null || true)"
CURRENT_GIT_EMAIL="$(git config --global user.email 2>/dev/null || true)"
if [ "$CURRENT_GIT_NAME" != "$OWNER_NAME" ] || [ "$CURRENT_GIT_EMAIL" != "$OWNER_EMAIL" ]; then
  echo
  echo "Your global git identity differs from what you entered:"
  echo "    git: ${CURRENT_GIT_NAME:-(unset)} <${CURRENT_GIT_EMAIL:-(unset)}>"
  echo "    you: $OWNER_NAME <$OWNER_EMAIL>"
  # It decides the author of every commit on this machine, so it is asked about
  # rather than assumed — but an unset identity blocks committing entirely.
  ANSWER="$(ask_change 'Set it to what you entered?')"
  case "$ANSWER" in
    [Nn]*)
      echo "    Set it yourself with:"
      echo "      git config --global user.name \"$OWNER_NAME\""
      echo "      git config --global user.email \"$OWNER_EMAIL\""
      ;;
    *)
      git config --global user.name "$OWNER_NAME"
      git config --global user.email "$OWNER_EMAIL"
      echo "    git        $OWNER_NAME <$OWNER_EMAIL>"
      ;;
  esac
fi

echo
echo "==> Done. Rules are in $DEST; start Claude in a project to use them."
