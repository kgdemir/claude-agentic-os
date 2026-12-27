#!/usr/bin/env bash
# Which gates `tools/check.sh --changed` picks, in a throwaway repository. A
# wrong pick skips a test without a word, so each kind of path is checked.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

REPO="$(mktemp -d)"
trap 'rm -rf "${REPO:?}"' EXIT
FAILURES=0
mkdir -p "$REPO/tools" "$REPO/.claude/hooks" "$REPO/docs"
cp tools/check.sh "$REPO/tools/check.sh"
echo old >"$REPO/.claude/hooks/old.py"
echo old >"$REPO/README.md"
git_repo() { git -C "$REPO" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false "$@"; }
git_repo init -q
git_repo add tools/check.sh .claude/hooks/old.py README.md
git_repo commit -q -m start

expect() { # expect <case> <wanted gates> [check.sh options]
  local name="$1" wanted="$2" got
  shift 2
  got="$("$REPO/tools/check.sh" "$@" --list | tr '\n' ' ')"
  [ "$got" = "$wanted " ] || {
    echo "!! $name: picked '$got', wanted '$wanted'" >&2
    FAILURES=$((FAILURES + 1))
  }
}
expect_new() { # expect_new <new file> <wanted gates>
  mkdir -p "$REPO/$(dirname "$1")"
  echo new >"$REPO/$1"
  expect "$1" "$2" --changed
  rm "${REPO:?}/${1:?}"
}

QUICK="shell-syntax hook-syntax check-values check-guides test-check"
INSTALL="test-install trial-install"
ALL="$QUICK test-hooks test-lsp-setup test-ask-llm test-ollama-pick $INSTALL"

expect "no option" "$ALL"
expect "nothing changed" "$QUICK" --changed
expect_new docs/adr/0001-x.md "$QUICK"
expect_new .claude/hooks/new.py "$QUICK test-hooks $INSTALL"
expect_new .claude/bin/ask-llm "$QUICK test-ask-llm $INSTALL"
expect_new .claude/bin/ask-llm-web "$QUICK test-ask-llm $INSTALL"
expect_new .claude/bin/lsp-setup "$QUICK test-lsp-setup $INSTALL"
expect_new .claude/bin/ollama-pick "$QUICK test-ollama-pick $INSTALL"
expect_new .claude/guides/core/x.md "$QUICK $INSTALL"
expect_new tools/test-hooks.sh "$QUICK test-hooks"
expect_new install.sh "$ALL"
expect_new .github/workflows/ci.yml "$ALL"
expect_new "some new file.txt" "$ALL"

echo edit >>"$REPO/README.md"
expect "edited doc" "$QUICK" --changed
git_repo mv .claude/hooks/old.py docs/old.md
expect "hook moved to docs, staged" "$QUICK test-hooks $INSTALL" --changed

[ "$FAILURES" -eq 0 ] || { echo "!! test-check: $FAILURES failed" >&2; exit 1; }
echo "check --changed ok"
