#!/usr/bin/env bash
# Exports the Web build and publishes it to the gh-pages branch (GitHub Pages).
#
# Usage (macOS / Linux / Git Bash):
#   GODOT=/Applications/Godot.app/Contents/MacOS/Godot ./tools/deploy_web.sh
#   NO_PUSH=1 ./tools/deploy_web.sh      # export + commit locally, don't push
#
# Needs Godot 4.3+ with the 4.3 web export templates installed.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-$(command -v godot || true)}"
if [ -z "$GODOT" ] && [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then
  GODOT=/Applications/Godot.app/Contents/MacOS/Godot
fi
if [ -z "$GODOT" ] || [ ! -e "$GODOT" ]; then
  echo "Godot 4.3+ not found. Set GODOT=/path/to/godot" >&2
  exit 1
fi

# 1) Export
OUT="$ROOT/build/web"
rm -rf "$OUT" && mkdir -p "$OUT"
echo "==> Exporting Web build with $GODOT"
"$GODOT" --headless --path "$ROOT" --export-release "Web" "$OUT/index.html" > /dev/null 2>&1 || true
if [ ! -f "$OUT/index.wasm" ]; then
  echo "Export failed (no index.wasm). Are the Godot 4.3 web export templates installed?" >&2
  exit 1
fi

# 2) Copy into a temporary gh-pages worktree
WT="$(mktemp -d)/gh-pages"
echo "==> Preparing gh-pages worktree"
git -C "$ROOT" fetch origin gh-pages
git -C "$ROOT" worktree add -B gh-pages "$WT" origin/gh-pages
trap 'git -C "$ROOT" worktree remove --force "$WT"' EXIT

find "$WT" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
cp -R "$OUT"/. "$WT"/
touch "$WT/.nojekyll"

git -C "$WT" add -A
if git -C "$WT" diff --cached --quiet; then
  echo "==> No changes in the web build; nothing to publish."
  exit 0
fi
git -C "$WT" commit -q -m "Deploy web build ($(date '+%Y-%m-%d %H:%M'))"
if [ -n "${NO_PUSH:-}" ]; then
  echo "==> Committed locally on gh-pages (not pushed because NO_PUSH is set)."
else
  git -C "$WT" push origin gh-pages
  echo "==> Published. GitHub Pages updates in about a minute."
fi
