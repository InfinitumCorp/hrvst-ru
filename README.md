# hrvst-ru

[HRVST] in Russia, by **Infinitum Corporation®**. Russian contributors' captures, packets, missions and
ledger live only on this server. This repo holds only what is specific to the Russia copy: server
setup, TLS, backups and checks. The app itself stays in
[InfinitumCorp/hrvst](https://github.com/InfinitumCorp/hrvst), pinned by commit in `site.env`.
No secrets are in this repo.

## What runs where

| | |
|---|---|
| Server | `hrvst-russia`, Yandex Cloud, Ubuntu 24.04, 2 vCPU / 4 GB / 20 GB SSD, `infinitum-product-sg` |
| Public name | `https://ru-hrvst.infinitumcorporation.ai` (Cloudflare DNS only, not proxied) |
| App | `hrvst.service` (systemd, user `hrvst`, Node 24, `--experimental-strip-types`) on port 7340 behind nginx. One release per source commit in `/opt/hrvst/releases`, 3 kept |
| Data | `/var/lib/hrvst/hrvst.json` (0700, user `hrvst`). Sealed nightly backup at 23:40 UTC to `/var/backups/hrvst/*.inf5` — inf512-v1, AES-256-GCM under a 512-bit master key (`/etc/hrvst/inf512.key`, root-only) — 7 kept, then the daily disk snapshot carries only ciphertext |
| Sign-in | Cumulus ID Russia, `https://ru-id.cumuluscloud.app`, client `hrvst` |
| Service token | Made on the server once (`/etc/hrvst/api-token`, root-only), never printed or copied off |
| Encryption at rest | inf512-v1 (512-bit key material: AES-256-GCM, HKDF-SHA-512). Backups are sealed; see `SECURITY-ENCRYPTION.md` |
| Billing | Off: Stripe does not serve Russia |
| AI / search | None set, so nothing about Russian contributors leaves the server. `setup.sh` refuses to run if any AI or search key is configured |
| TLS | Let's Encrypt (webroot, no email), renewed by `certbot.timer`. Until the certificate exists, HTTP answers 503 so no personal data goes over plain HTTP |

HRVST has no runtime dependencies, so the package is just `package.json` and `src/`; the server needs no
GitHub or npm.

## Deploy or upgrade

```bash
# bump SOURCE_SHA in site.env to a newer InfinitumCorp/hrvst main commit, then:
bash scripts/deploy.sh
bash scripts/check.sh
```

`deploy.sh` downloads the pinned commit, uploads the app and runs `scripts/setup.sh` on the server over
SSH, with retries because SSH from outside Russia is flaky at times. `setup.sh` is safe to re-run.

## First time

1. Create the server (see `infra/yandex-cloud.md` in InfinitumCorp/infinitum-revenue for the standard
   shape), reserve a static IP, add its disk to the `daily-data-servers` snapshot schedule.
2. Make sure Cumulus ID has the `hrvst` client with origin `https://ru-hrvst.infinitumcorporation.ai`
   (`packages/cid/src/id-clients.ts` in InfinitumCorp/infinitum-nexus), deployed to `ru-id`.
3. Add `hrvst-russia` to `~/.ssh/config` on the PC (user `yc-user`, key `yandex_infinitum`).
4. `bash scripts/deploy.sh`.
5. Add a DNS-only `A` record `ru-hrvst.infinitumcorporation.ai` → the static IP, then run
   `bash scripts/deploy.sh` again for HTTPS.
6. Run the `check` workflow by hand (Actions → check → Run workflow) to test from outside.

## Checks

`scripts/check.sh`: `/healthz` answers with file storage, the web app signs in at Cumulus ID Russia,
`/v1/board` needs sign-in, HTTP → HTTPS 301, HSTS. CI runs `shellcheck`, validates `site.env` and
checks that no AI or search key is in the repo on every push; the live check is manual only.
