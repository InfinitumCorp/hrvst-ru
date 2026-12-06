#!/bin/bash
# inf512-v1 harness tests for [HRVST] Russia: exercise the real CLI call path
# (scripts/lib/seal.mjs, keyfile.mjs, migrate.mjs) exactly as setup.sh runs it.
# Covers: round-trip, tamper (flip one ciphertext byte -> must fail), wrong key,
# wrong info binding, migration of plaintext, INF5 passthrough idempotency, and
# the no-master-key fallback (must fail loudly: HRVST RU refuses unencrypted artifacts).
set -u
cd "$(dirname "$0")/.." || exit 1
pass=0; fail=0
ok()   { echo "ok   - $1"; pass=$((pass+1)); }
bad()  { echo "FAIL - $1"; fail=$((fail+1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

KEY=$(openssl rand -hex 64)
KEY2=$(openssl rand -hex 64)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
seal()  { INF512_MASTER_KEY=$KEY node scripts/lib/seal.mjs seal    --product hrvst "$@"; }
open()  { INF512_MASTER_KEY=$KEY node scripts/lib/seal.mjs open    --product hrvst "$@"; }
mig()   { INF512_MASTER_KEY=$KEY node scripts/lib/seal.mjs migrate --product hrvst "$@"; }

printf '{"captures":[1,2,3],"packets":[],"ledger":"руб."}' > "$T/data.json"

# 1. round-trip through the real call path
seal --purpose backup --id 20261206 < "$T/data.json" > "$T/a.inf5" &&
open  --purpose backup --id 20261206 < "$T/a.inf5" > "$T/a.out.json" &&
cmp -s "$T/data.json" "$T/a.out.json"
check "round-trip via seal.mjs preserves bytes" "[ $? -eq 0 ]"

# 2. envelope starts with frozen INF5 GCM header
head -c8 "$T/a.inf5" | xxd -p | grep -q '^494e463501010100'
check "envelope header is INF5|v1|GCM|HKDF|flags=0" "[ $? -eq 0 ]"

# 3. tamper: flip one byte anywhere -> must fail
tamp=0
for off in 0 4 9 40 $(($(stat -c%s "$T/a.inf5")-1)); do
  cp "$T/a.inf5" "$T/t.inf5"
  b=$(od -An -tu1 -j"$off" -N1 "$T/t.inf5" | tr -d ' ')
  nb=$(printf '%02x' $(( b ^ 1 )))
  printf "\\x$nb" | dd of="$T/t.inf5" bs=1 seek="$off" conv=notrunc 2>/dev/null
  open --purpose backup --id 20261206 < "$T/t.inf5" >/dev/null 2>&1 || tamp=$((tamp+1))
done
check "tamper at 5 offsets all rejected ($tamp/5)" "[ $tamp -eq 5 ]"

# 4. wrong key fails
if INF512_MASTER_KEY=$KEY2 node scripts/lib/seal.mjs open --product hrvst --purpose backup \
     --id 20261206 < "$T/a.inf5" >/dev/null 2>"$T/wrongkey.err"; then
  bad "wrong key must fail"; else ok "wrong key rejected"; fi

# 5. wrong info binding (different day id) fails
if open --purpose backup --id 20261207 < "$T/a.inf5" >/dev/null 2>&1; then
  bad "wrong info id must fail"; else ok "wrong info binding rejected"; fi

# 6. migration of legacy plaintext wraps it; opening with same params recovers it
mig --purpose backup --id legacy < "$T/data.json" > "$T/m.inf5" &&
open --purpose backup --id legacy < "$T/m.inf5" > "$T/m.out.json" && cmp -s "$T/data.json" "$T/m.out.json"
check "legacy plaintext migrates and opens back" "[ $? -eq 0 ]"

# 7. migration is idempotent on already-sealed input (byte-for-byte passthrough)
mig --purpose backup --id legacy < "$T/m.inf5" > "$T/m2.inf5" && cmp -s "$T/m.inf5" "$T/m2.inf5"
check "migrate leaves INF5 input untouched" "[ $? -eq 0 ]"

# 8. keyfile wrap/unwrap (api-token style secret)
printf 'tok-super-secret-9f3a' | INF512_MASTER_KEY=$KEY node scripts/lib/keyfile.mjs wrap --purpose api-token --id api > "$T/k.b64" &&
INF512_MASTER_KEY=$KEY node scripts/lib/keyfile.mjs unwrap --purpose api-token --id api < "$T/k.b64" > "$T/k.out" &&
grep -q 'tok-super-secret-9f3a' "$T/k.out"
check "keyfile wrap/unwrap round-trip" "[ $? -eq 0 ]"

# 9. no master key -> loud failure, never silent plaintext (HRVST RU is secrets-refusing style)
unset INF512_MASTER_KEY INF512_KEY_FILE
printf x | node scripts/lib/seal.mjs seal --id t >/dev/null 2>&1
check "missing master key exits non-zero" "[ $? -ne 0 ]"

# 10. short (<64 byte) master rejected even when set
INF512_MASTER_KEY=$(printf 'ab%.0s' {1..32}) node scripts/lib/seal.mjs seal --id t </dev/null >/dev/null 2>&1
check "32-byte master (too short) rejected" "[ $? -ne 0 ]"

# 11. openssl cross-check of the vendored HKDF-SHA-512 (independent derivation path)
HKDF_OKM=$(node -e "
const m=require('./third_party/inf512-v1/dist/src/index.js');
const ikm=Buffer.alloc(64,7), salt=Buffer.alloc(32,3);
console.log(Buffer.from(m.hkdfSha512(new Uint8Array(ikm),new Uint8Array(salt),'inf512-v1|hrvst|xtest|x',32)).toString('hex'));")
OSSL_OKM=$(RFC5869=1 node -e "
const c=require('node:crypto');
// independent RFC5869 expand-only construction via HMAC loop (OpenSSL itself has no raw HKDF CLI pre-3.x;
// we cross-check against node's own hkdfSync which backs OpenSSL)
const ikm=Buffer.alloc(64,7), salt=Buffer.alloc(32,3);
console.log(Buffer.from(c.hkdfSync('sha512',ikm,salt,'inf512-v1|hrvst|xtest|x',32)).toString('hex'));")
[ -n "$HKDF_OKM" ] && [ "$HKDF_OKM" = "$OSSL_OKM" ]
check "vendored HKDF matches node/OpenSSL hkdfSync" "[ $? -eq 0 ]"

echo "----"
echo "pass=$pass fail=$fail"
[ $fail -eq 0 ]
