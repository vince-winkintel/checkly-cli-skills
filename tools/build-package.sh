#!/bin/bash
# Stage the publishable skill package into dist/checkly-cli-skills/.
#
# Uses `git archive`, so the package contains only tracked files and honors
# the `export-ignore` entries in .gitattributes. Refuses a dirty working tree
# unless ALLOW_DIRTY=1, in which case the tracked working-tree state is staged
# instead of HEAD (new files must be `git add`ed first to be included).

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/dist/checkly-cli-skills"
cd "$ROOT"

TREE=HEAD
if [ -n "$(git status --porcelain)" ]; then
  if [ "${ALLOW_DIRTY:-0}" != "1" ]; then
    echo "error: working tree is dirty; commit first or set ALLOW_DIRTY=1" >&2
    exit 1
  fi
  TREE="$(git stash create)"
  [ -n "$TREE" ] || TREE=HEAD
fi

rm -rf "$OUT"
mkdir -p "$OUT"
# --worktree-attributes: a dirty-tree build must honor uncommitted .gitattributes edits.
git archive --format=tar --worktree-attributes "$TREE" | tar -x -C "$OUT"

echo "Staged $(cd "$OUT" && find . -type f | wc -l | tr -d ' ') files in $OUT:" >&2
(cd "$OUT" && find . -type f | sed 's|^\./||' | sort)
