#!/bin/bash
# Upload [HRVST] at the pinned commit to the Russia server and run setup.sh there.
# Usage: bash scripts/deploy.sh            (everything comes from site.env)
#        DRY_RUN=1 bash scripts/deploy.sh  (package only, keep the .tgz here)
# The server never needs GitHub, which is often unreachable from inside Russia.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1
# shellcheck source=/dev/null
. ./site.env
: "${NAME:?}" "${SOURCE_REPO:?}" "${SOURCE_SHA:?}" "${SSH_HOST:?}"
SSH_OPTS=(-o ConnectTimeout=30 -o ConnectionAttempts=5 -o ServerAliveInterval=15 -o ServerAliveCountMax=8)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
retry() { local n; for n in 1 2 3 4 5; do "$@" && return 0; echo "retry $n: $*" >&2; sleep 5; done; return 1; }

echo "[$NAME] fetching $SOURCE_REPO@$SOURCE_SHA"
mkdir -p "$TMP/src"
retry curl -fsSL --retry 3 -o "$TMP/src.tgz" "https://codeload.github.com/$SOURCE_REPO/tar.gz/$SOURCE_SHA"
tar -xzf "$TMP/src.tgz" --strip-components=1 -C "$TMP/src"
test -f "$TMP/src/src/server.ts" || { echo "[$NAME] no src/server.ts at $SOURCE_SHA" >&2; exit 1; }
# Only what runs: the server code and its web app. No tests, examples or demo data.
tar -czf "$TMP/app.tgz" -C "$TMP/src" package.json src
echo "[$NAME] package $(du -h "$TMP/app.tgz" | cut -f1), $(tar -tzf "$TMP/app.tgz" | grep -vc '/$') files"
# inf512-v1 sealed-backup support: vendored reference build + helper scripts (no secrets inside).
test -f third_party/inf512-v1/dist/src/index.js || { echo "[$NAME] third_party/inf512-v1/dist missing: run third_party/inf512-v1.tsconfig.json compile first" >&2; exit 1; }
tar -czf "$TMP/inf512.tgz" third_party/inf512-v1/dist/src scripts/lib/master.mjs scripts/lib/seal.mjs
if [ "${DRY_RUN:-}" = 1 ]; then
  cp "$TMP/app.tgz" "${DRY_RUN_OUT:-./$NAME-$SOURCE_SHA.tgz}"
  echo "[$NAME] DRY_RUN=1: package kept, nothing uploaded"; exit 0
fi
retry ssh "${SSH_OPTS[@]}" "$SSH_HOST" "cat > /tmp/$NAME-$SOURCE_SHA.tgz" < "$TMP/app.tgz"
retry ssh "${SSH_OPTS[@]}" "$SSH_HOST" "cat > /tmp/$NAME-inf512.tgz" < "$TMP/inf512.tgz"
retry sh -c 'cat site.env scripts/setup.sh | ssh "$@" bash -s' _ "${SSH_OPTS[@]}" "$SSH_HOST"
echo "[$NAME] deployed $SOURCE_SHA to $SSH_HOST"
