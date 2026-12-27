#!/usr/bin/env bash
# The gates, run side by side; every failing one is reported with its output.
#   tools/check.sh            every gate: before a push, and what CI runs
#   tools/check.sh --changed  only the gates the uncommitted changes can affect
#   --list                    with either: print the gates it would run and stop
# A path with no rule in gates_for() runs every gate, so a new file is never
# skipped by mistake.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Short ones, so they always run.
QUICK_GATES="shell-syntax hook-syntax check-values check-guides test-check"
ALL_GATES="$QUICK_GATES test-hooks test-lsp-setup test-ask-llm test-ollama-pick test-install trial-install"

gates_for() { # gates_for <path>: the gates, beyond the quick ones, this path can affect
  case "$1" in
    .claude/hooks/*) echo "test-hooks test-install trial-install" ;;
    .claude/bin/ask-llm | .claude/bin/ask-llm-web) echo "test-ask-llm test-install trial-install" ;;
    .claude/bin/lsp-setup) echo "test-lsp-setup test-install trial-install" ;;
    .claude/bin/ollama-pick) echo "test-ollama-pick test-install trial-install" ;;
    .claude/*) echo "test-install trial-install" ;;
    tools/test-hooks.sh | tools/test-lsp-setup.sh | tools/test-ask-llm.sh | \
      tools/test-ollama-pick.sh | tools/test-install.sh) basename "$1" .sh ;;
    tools/test-check.sh | tools/check-values.sh | tools/check-guides.sh | tools/check-guides.baseline) ;;
    tools/sync-live.sh | tools/cleanup-cache.sh) ;; # no test of their own
    docs/* | README.md | CONTRIBUTING.md | SECURITY.md | CLAUDE.md | LICENSE) ;;
    *) echo "$ALL_GATES" ;;
  esac
}

changed_paths() { # both names of a rename, and new files not yet added
  git diff --name-only --no-renames HEAD
  git ls-files --others --exclude-standard
}

shell_syntax() {
  local script
  for script in install.sh tools/*.sh .claude/statusline.sh .claude/bin/runclaude; do
    bash -n "$script" || return 1
  done
}

hook_syntax() {
  # compile() instead of py_compile, so no __pycache__ is left in the pack.
  python3 -I -c 'import sys
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as fh:
        compile(fh.read(), path, "exec")' .claude/hooks/*.py .claude/bin/lsp-setup \
    .claude/bin/ask-llm .claude/bin/ask-llm-web .claude/bin/ollama-pick
}

trial_install() {
  local trial="$WORK/trial"
  # A plugin file of the person's own that uses {{UPPER}} syntax must not stop a
  # re-run: the installer checks only the files it wrote.
  mkdir -p "$trial/plugins/someone-else"
  printf 'Fill in {{AGENT_NAME}}.\n' >"$trial/plugins/someone-else/SKILL.md"
  CLAUDE_HOME="$trial" ./install.sh -y --language English --name "Trial Owner" --github trial \
    --email trial@example.com --project-root "$trial/projects" --with-project-location \
    --no-plugins --no-launcher --no-statusline --no-deps </dev/null || {
    echo "!! trial install failed" >&2
    return 1
  }
  if LC_ALL=C grep -rlE '\{\{[A-Z_]+\}\}' "$trial" --include='*.md' --exclude-dir=plugins; then
    echo "!! placeholders left unfilled in the files above" >&2
    return 1
  fi
}

run_gate() {
  case "$1" in
    shell-syntax) shell_syntax ;;
    hook-syntax) hook_syntax ;;
    trial-install) trial_install ;;
    *) "tools/$1.sh" ;;
  esac
}

CHANGED=0
LIST=0
for arg in "$@"; do
  case "$arg" in
    --changed) CHANGED=1 ;;
    --list) LIST=1 ;;
    *) echo "usage: tools/check.sh [--changed] [--list]" >&2; exit 2 ;;
  esac
done

GATES="$ALL_GATES"
if [ "$CHANGED" -eq 1 ]; then
  PATHS="$(changed_paths)" # on its own line, so a failing git stops the run
  WANTED=" $QUICK_GATES "
  while IFS= read -r path; do
    [ -z "$path" ] || WANTED="$WANTED$(gates_for "$path" | tr '\n' ' ') "
  done <<<"$PATHS"
  GATES=""
  for gate in $ALL_GATES; do
    case "$WANTED" in *" $gate "*) GATES="$GATES $gate" ;; esac
  done
fi
if [ "$LIST" -eq 1 ]; then
  for gate in $GATES; do echo "$gate"; done
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
PIDS=""
for gate in $GATES; do
  run_gate "$gate" >"$WORK/$gate.log" 2>&1 &
  PIDS="$PIDS $gate:$!"
done
FAILED=""
for entry in $PIDS; do
  gate="${entry%%:*}"
  if wait "${entry##*:}"; then
    echo "ok   $gate"
  else
    echo "FAIL $gate"
    cat "$WORK/$gate.log"
    FAILED="$FAILED $gate"
  fi
done
if [ -n "$FAILED" ]; then
  echo "!! failed:$FAILED" >&2
  exit 1
fi
SKIPPED=""
for gate in $ALL_GATES; do
  case " $GATES " in *" $gate "*) ;; *) SKIPPED="$SKIPPED $gate" ;; esac
done
if [ -n "$SKIPPED" ]; then
  echo "affected gates passed; not run:$SKIPPED"
else
  echo "all gates passed"
fi
