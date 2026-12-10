#!/usr/bin/env bash
# Fails when README.md or the working-rules guide quotes a settings value that
# no longer matches install.sh, the single source for those values, or when the
# network guide quotes a download limit other than the hook's, or a doc lists
# other plugins than PLUGINS_OFF. Docs cannot read a shell variable, so this
# check is what keeps them in step.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

INSTALLER="install.sh"
README="README.md"
GUIDE=".claude/guides/core/agent-working-rules.md"
TOKENS_PER_K=1000

value_of() { # value_of <NAME>: the quoted value assigned to NAME in install.sh
  local line
  line="$(grep -E "^$1=\"[^\"]*\"$" "$INSTALLER")" || {
    echo "!! $INSTALLER: no $1=\"...\" line" >&2
    exit 1
  }
  line="${line#*=\"}"
  printf '%s\n' "${line%\"}"
}

TTL="$(value_of SUBAGENT_CACHE_TTL)"
WINDOW="$(value_of AUTO_COMPACT_WINDOW)"

# The download size limit lives in the hook that enforces it.
HOOK=".claude/hooks/check-bash-command.py"
NETWORK_GUIDE=".claude/guides/core/network-downloads.md"
SMALL_MB="$(sed -n 's/^SMALL_DOWNLOAD_MB = \([0-9][0-9]*\)$/\1/p' "$HOOK")"
if [ -z "$SMALL_MB" ]; then
  echo "!! $HOOK: no SMALL_DOWNLOAD_MB = <number> line" >&2
  exit 1
fi

FAILED=0
expect() { # expect <file> <fixed string>
  if ! grep -qF -- "$2" "$1"; then
    echo "!! $1 does not contain: $2" >&2
    FAILED=1
  fi
}

expect "$README" "| \`subagentPromptCacheTtl\` | \`$TTL\` |"
expect "$README" "| \`env.CLAUDE_CODE_AUTO_COMPACT_WINDOW\` | \`$WINDOW\` |"
expect "$README" "compacting at $((WINDOW / TOKENS_PER_K))k tokens"
expect "$GUIDE" "sets \`subagentPromptCacheTtl\` to \`$TTL\`"
expect "$NETWORK_GUIDE" "Under $SMALL_MB MB in total"
expect "$NETWORK_GUIDE" "counts as $SMALL_MB MB or more"
expect "$NETWORK_GUIDE" "$SMALL_MB MB or more: ask"
expect ".claude/CLAUDE.md" "($SMALL_MB MB limit)"
# The plugins installed off, quoted in install.sh order: `a`, `b`, ...
OFF_LIST="$(value_of PLUGINS_OFF | sed -e 's/[^ ][^ ]*/`&`/g' -e 's/ /, /g')"
expect ".claude/CLAUDE.md" "$OFF_LIST"
expect "$README" "$OFF_LIST"

if [ "$FAILED" -ne 0 ]; then
  echo "Docs quote values that differ from $INSTALLER or $HOOK (TTL=$TTL, window=$WINDOW, download limit=$SMALL_MB MB)." >&2
  exit 1
fi
echo "values ok: subagentPromptCacheTtl=$TTL, CLAUDE_CODE_AUTO_COMPACT_WINDOW=$WINDOW, SMALL_DOWNLOAD_MB=$SMALL_MB"
