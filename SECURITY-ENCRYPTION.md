# Security: encryption at rest in [HRVST] Russia (inf512-v1)

**There is no "AES-512".** This repo uses **inf512-v1** — *512-bit key material*: a 512-bit master
key, AES-256-GCM, HKDF-SHA-512, HMAC-SHA-512, SHA-512. The reference implementation is vendored
**unmodified** at `third_party/inf512-v1/` (upstream commit in `third_party/UPSTREAM.md`); the frozen
envelope vectors in `third_party/inf512-v1/vectors/inf512-v1.json` are the contract.

## What is covered

| Data | Where | Protection |
|---|---|---|
| Nightly data-file backups (captures, packets, missions, ledger of Russian contributors) | `/var/backups/hrvst/hrvst-YYYYMMDD.inf5` | inf512-v1 GCM envelope: AES-256-GCM under an HKDF-SHA-512 subkey of the 512-bit master; salt, nonce and purpose-bound info string per envelope |
| Secrets that must live in a file (e.g. wrapped copies of the API token) | via `scripts/lib/keyfile.mjs` | Same GCM envelope, base64-wrapped |
| Server data file `/var/lib/hrvst/hrvst.json` | on disk 0700, user `hrvst`, behind systemd `ProtectSystem=strict` | File-mode protection only — plaintext in process scope is out of scope for this repo (the app lives in InfinitumCorp/hrvst) |
| Daily disk snapshot | Yandex Cloud | Carries only **sealed** `.inf5` backups of the data file, never plaintext |

Legacy plaintext is migrated on write with `migrateToGcm`: input already carrying a valid INF5
header passes through byte-for-byte (re-runs are safe), anything else is sealed.

## How it runs

- `scripts/lib/seal.mjs seal|open|migrate --product hrvst --purpose <p> --id <id>` — stdin/stdout,
  used by the nightly backup unit. Exit non-zero with a clear message when no key material.
- The info string binds product + purpose + date/id (`infoString("hrvst", "backup", "<date>")`), so a
  backup envelope cannot be opened under another purpose or day.
- Helper library `scripts/lib/inf512.sh` handles key loading; Node helpers import the compiled
  vendored build (`third_party/inf512-v1/dist/src/index.js`) — no runtime npm dependencies.

## Master key

- 64 random bytes (= 512 bits of key material) hex, generated once on the server by `setup.sh`
  (`openssl rand -hex 64`) into `/etc/hrvst/inf512.key`, mode 0600 root:root. **Never committed;
  never printed; never copied off the server.**
- The service reads it from a 0400 copy at `/run/hrvst-inf512-key` installed by `ExecStartPre`;
  the backup job likewise at `/run/hrvst-inf512-key-backup`. Only root and the `hrvst` user read it.
- Rotation: generate a new key, keep the old one until every sealed artifact has been re-sealed or
  expired, then destroy it. Envelopes carry no key id, so record which artifacts were sealed with
  which generation during the overlap window.
- Without a master key the tools fail loudly (non-zero exit). HRVST RU's standing rule is that
  personal data must not sit unencrypted, so there is deliberately **no plaintext fallback** for new
  backups; a missing key stops the pipeline instead.

## Verification / tests

- `test/inf512.test.ts`, `test/negative.test.ts`: all known-answer vectors (sha512, HMAC, HKDF, GCM
  envelopes, XTS raw + envelope, Argon2id), tamper-flip-one-byte, wrong-key, wrong-info, malformed
  headers, XTS edge rules, and node↔web path byte-parity.
- `test/harness.sh`: round-trip through the real CLI call path, tamper, wrong key/info binding,
  legacy migration + INF5 passthrough idempotency, keyfile wrap/unwrap, no-key loud failure, short
  master rejection, HKDF cross-check against OpenSSL-backed `crypto.hkdfSync`.
- CI: `.github/workflows/inf512.yml` compiles the vendored lib + tests and runs both suites.

## Deliberately NOT covered

- **Transport**: TLS is handled by nginx/Let's Encrypt (see README); nothing here touches traffic.
- **The app's own database writes**: `/var/lib/hrvst/hrvst.json` itself stays plaintext while in
  production use — sealing it happens at the nightly backup boundary. Encrypting the live file would
  require changes in InfinitumCorp/hrvst (not this repo).
- **Searchable fields / indexes**: no field-level or search-preserving encryption anywhere.
- **Derived login hashes**: Cumulus ID authentication tokens are verified via TLS; not re-encrypted.
- **Third-party internals**: nginx spool files, system logs, certbot state are outside this change.
- **Metadata**: envelope sizes and info strings are visible; timing is not constant-noise.
- Per-envelope MAC does not stop whole-envelope rollback (an attacker who can replace backups could
  restore an older valid one); server access controls are the defense there.
- Not FIPS validated. Random 96-bit GCM nonces are safe for ~2^32 messages per subkey; fresh salt
  per envelope gives each its own subkey.
