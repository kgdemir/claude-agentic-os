#!/usr/bin/env bash
# Runs install.sh in throwaway homes with a stub claude and checks the guide
# the plain-text trigger row names (ADR-0026). Nothing real is installed: no
# plugins, deps or statusline.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAILURES=0
fail() { echo "!! $*" >&2; FAILURES=$((FAILURES + 1)); }

TEXT_ROW_ASK_LLM="guides/tools/ask-llm.md"
TEXT_ROW_CLAUDE="guides/addons/text-tasks-in-claude.md"

STUBS="$WORK/stubs"
mkdir -p "$STUBS/linux"
printf '#!/bin/sh\nexit 0\n' >"$STUBS/linux/claude"
chmod +x "$STUBS"/*/*

# run <case> <os> [install.sh options]: one install into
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

# Linux: ask-llm comes with the launcher; with neither, plain text stays in Claude.
run no-launcher linux --no-launcher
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
