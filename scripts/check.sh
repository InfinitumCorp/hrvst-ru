#!/bin/bash
# Live checks for [HRVST] Russia, run from anywhere: bash scripts/check.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
# shellcheck source=/dev/null
. ./site.env
BASE="https://$HOST"
fail=0
check() { local label=$1; shift; if "$@"; then echo "ok   $label"; else echo "FAIL $label"; fail=1; fi; }

health=$(curl -fsS -m 20 "$BASE/healthz" 2>/dev/null || true)
check "healthz answers" grep -q '"product":"hrvst"' <<<"$health"
check "data kept in a file, not memory" grep -q '"storage":"file"' <<<"$health"
page=$(curl -fsS -m 20 "$BASE/" 2>/dev/null || true)
check "web app signs in at $CID_ISSUER" grep -q "data-issuer=\"$CID_ISSUER\"" <<<"$page"
code=$(curl -s -o /dev/null -m 20 -w '%{http_code}' "$BASE/v1/board")
check "board needs sign-in (got $code)" test "$code" = 401
code=$(curl -s -o /dev/null -m 20 -w '%{http_code}' "http://$HOST/")
check "HTTP redirects to HTTPS (got $code)" test "$code" = 301
hdrs=$(curl -sSI -m 20 "$BASE/healthz" 2>/dev/null | tr -d '\r')
check "HSTS" grep -qi '^strict-transport-security:' <<<"$hdrs"
exit $fail
