#!/usr/bin/env bash
# Runs install.sh in throwaway homes: on Linux, and as Git Bash on Windows with
# stub uname, cygpath and claude, and a python3 that is the Microsoft Store
# alias, so the Windows paths run here without Windows (ADR-0026). Nothing real
# is installed: no plugins, deps or statusline.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Resolved: macOS temp folders sit behind the link /var, and the cygpath stub resolves links.
# Two steps: a failed mktemp must stop here, or the trap would delete the checkout.
WORK="$(mktemp -d)"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
FAILURES=0
fail() { echo "!! $*" >&2; FAILURES=$((FAILURES + 1)); }

TEXT_ROW_ASK_LLM="guides/tools/ask-llm.md"
TEXT_ROW_CLAUDE="guides/addons/text-tasks-in-claude.md"
REAL_PYTHON="$(command -v python3)"

STUBS="$WORK/stubs"
mkdir -p "$STUBS/linux" "$STUBS/windows"
for dir in linux windows; do
  printf '#!/bin/sh\nexit 0\n' >"$STUBS/$dir/claude"
done
cat >"$STUBS/windows/uname" <<'SH'
#!/bin/sh
[ "$1" = "-s" ] && { echo MINGW64_NT-10.0-26100; exit 0; }
exec /usr/bin/uname "$@"
SH
# cygpath -m turns /c/Users/... into C:/Users/...; here it resolves the link
# `home-link`, so a path that skipped it still names the link.
cat >"$STUBS/windows/cygpath" <<'SH'
#!/bin/sh
[ "$1" = "-m" ] || exit 1
echo "$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")"
SH
cat >"$STUBS/windows/python3" <<'SH'
#!/bin/sh
echo "Python was not found; run without arguments to install from the Microsoft Store" >&2
exit 49
SH
printf '#!/bin/sh\nexec "%s" "$@"\n' "$REAL_PYTHON" >"$STUBS/windows/python"
chmod +x "$STUBS"/*/*

# run <case> <linux|windows> [install.sh options]: one install into
# $WORK/<case>/home-link/.claude, with -y and nothing real installed.
run() {
  local name="$1" os="$2"
  shift 2
  mkdir -p "$WORK/$name/home"
  [ -e "$WORK/$name/home-link" ] || ln -s home "$WORK/$name/home-link"
  HOME="$WORK/$name/home-link" CLAUDE_HOME="$WORK/$name/home-link/.claude" PATH="$STUBS/$os:$PATH" \
    ./install.sh -y --language English --name "Trial Owner" --github trial --email trial@example.com \
    --no-plugins --no-statusline --no-deps "$@" </dev/null >"$WORK/$name.log" 2>&1 || {
    tail -5 "$WORK/$name.log" >&2
    fail "$name: install.sh exited non-zero"
  }
}

# row_is <case> <guide>: the plain-text trigger row of the installed CLAUDE.md names <guide>.
row_is() {
  grep -q "^| Plain text work .*~/.claude/$2" "$WORK/$1/home/.claude/CLAUDE.md" ||
    fail "$1: plain-text row does not name $2"
}

# Windows: a python3 that is the Store alias, a projects folder under /c/, and
# a hook set up by hand before, as on the PC the README describes.
WIN_DEST="$WORK/windows/home/.claude"
mkdir -p "$WIN_DEST"
HAND_HOOK="python \"$WIN_DEST/hooks/check-bash-command.py\"" "$REAL_PYTHON" -c '
import json, os, sys
hook = {"type": "command", "command": os.environ["HAND_HOOK"]}
json.dump({"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [hook]}]}}, open(sys.argv[1], "w"))
' "$WIN_DEST/settings.json"
run windows windows
if grep -rlq "home-link" "$WIN_DEST/CLAUDE.md" "$WIN_DEST/guides" "$WIN_DEST/settings.json"; then
  fail "windows: a path skipped cygpath: $(grep -rl "home-link" "$WIN_DEST" | head -3 | tr '\n' ' ')"
fi
grep -q "$WORK/windows/home/claude" "$WIN_DEST/guides/addons/project-location.md" ||
  fail "windows: project-location.md does not name the C:/ projects folder"
WIN_DEST="$WIN_DEST" "$REAL_PYTHON" -c '
import json, os, sys
dest = os.environ["WIN_DEST"]
hooks = json.load(open(os.path.join(dest, "settings.json"))).get("hooks", {})
commands = [h["command"] for entries in hooks.values() for e in entries for h in e["hooks"]]
bash = [c for c in commands if "check-bash-command.py" in c]
wrong = [c for c in commands if not c.startswith(f"python -X utf8 \"{dest}/hooks/")]
if len(bash) != 1 or wrong or len(commands) != 9:
    sys.exit(f"windows: hooks {commands}")
' || fail "windows: hooks not registered once each as python -X utf8 \"C:/...\""
row_is windows "$TEXT_ROW_CLAUDE"

# Linux: ask-llm comes with the launcher; with neither, plain text stays in Claude.
# An older pack left the docs guides in core/: that copy must not stay readable.
MOVED="$WORK/no-launcher/home/.claude/guides"
mkdir -p "$MOVED/core"
echo old >"$MOVED/core/docs-updates.md"
run no-launcher linux --no-launcher
[ ! -e "$MOVED/core/docs-updates.md" ] && ls "$MOVED"/core/docs-updates.md.backup-* >/dev/null 2>&1 &&
  [ -f "$MOVED/features/docs-updates.md" ] || fail "no-launcher: the old core/docs-updates.md was not moved aside"
row_is no-launcher "$TEXT_ROW_CLAUDE"

# ask-llm installed before: -y keeps it, a "no" is kept by later -y runs, and
# --with-other-models brings it back.
mkdir -p "$WORK/saved/home/.claude/bin"
printf '#!/bin/sh\nexit 0\n' >"$WORK/saved/home/.claude/bin/ask-llm"
chmod +x "$WORK/saved/home/.claude/bin/ask-llm"
run saved linux
row_is saved "$TEXT_ROW_ASK_LLM"
run saved linux --no-other-models
row_is saved "$TEXT_ROW_CLAUDE"
run saved linux
row_is saved "$TEXT_ROW_CLAUDE"
run saved linux --with-other-models
row_is saved "$TEXT_ROW_ASK_LLM"

if [ "$FAILURES" -gt 0 ]; then
  echo "!! test-install: $FAILURES failed" >&2
  exit 1
fi
echo "install ok"
