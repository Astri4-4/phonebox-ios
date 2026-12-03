#!/usr/bin/env bash
# Refreshes www/ (the web panel the app shows) from upstream PhoneBox's Android assets, the panel's single source.
#
#   scripts/sync-panel.sh [ref]     # ref: an upstream tag, branch or commit; default: the one in www/UPSTREAM
#
# Review the diff afterwards: the iOS shell implements the bridge methods listed in NativeBridge.methods, and a
# panel that starts calling a new one simply sees it as unavailable until it is added there.
set -euo pipefail

repo="https://github.com/ersinkoc/phonebox"
root="$(cd "$(dirname "$0")/.." && pwd)"
ref="${1:-$(sed -n 's/^commit: //p' "$root/www/UPSTREAM")}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

git -C "$work" init -q
git -C "$work" remote add origin "$repo"
git -C "$work" fetch -q --depth 1 origin "$ref"
git -C "$work" checkout -q FETCH_HEAD
commit="$(git -C "$work" rev-parse HEAD)"
src="$work/android/app/src/main/assets/www"
test -f "$src/index.html" || { echo "no panel at $src" >&2; exit 1; }

rsync -a --delete --exclude UPSTREAM "$src/" "$root/www/"
printf 'repository: %s\ncommit: %s\npath: android/app/src/main/assets/www\n' "$repo" "$commit" > "$root/www/UPSTREAM"
echo "www/ now matches $repo@$commit"
