#!/bin/bash
# [HRVST] in Russia on Yandex Cloud (hrvst-russia, Ubuntu 24.04). Russian contributors' captures, packets,
# missions and ledger live only on this server, in one data file. Re-runnable; run again to upgrade.
# Run from the PC with scripts/deploy.sh, which uploads the pinned code to /tmp/hrvst-$SOURCE_SHA.tgz
# and pipes site.env + this script here. No secrets in this repo: the API token is made on the server.
set -euo pipefail
: "${NAME:?}" "${HOST:?}" "${SOURCE_SHA:?}" "${CID_ISSUER:?}"
log() { echo "[$NAME] $*"; }
NODE_VERSION=v24.11.0
PORT=7340
PKG=/tmp/$NAME-$SOURCE_SHA.tgz

sudo DEBIAN_FRONTEND=noninteractive apt-get -qq update >/dev/null
sudo DEBIAN_FRONTEND=noninteractive apt-get -qq install -y nginx certbot xz-utils >/dev/null

# Node (official build, checksum-verified)
if [ "$(/usr/local/bin/node -v 2>/dev/null || true)" != "$NODE_VERSION" ]; then
  TMP=$(mktemp -d)
  f="node-$NODE_VERSION-linux-x64.tar.xz"
  curl -fsSL -o "$TMP/$f" "https://nodejs.org/dist/$NODE_VERSION/$f"
  curl -fsSL -o "$TMP/SHASUMS256.txt" "https://nodejs.org/dist/$NODE_VERSION/SHASUMS256.txt"
  (cd "$TMP" && grep " $f\$" SHASUMS256.txt | sha256sum -c - >/dev/null)
  sudo tar -xJf "$TMP/$f" -C /usr/local --strip-components=1 --no-same-owner
  rm -rf "$TMP"
fi
log "node $(/usr/local/bin/node -v)"

id hrvst >/dev/null 2>&1 || sudo useradd --system --home-dir /var/lib/hrvst --shell /usr/sbin/nologin hrvst
sudo install -d -o hrvst -g hrvst -m 0700 /var/lib/hrvst
sudo install -d -m 0700 /etc/hrvst /var/backups/hrvst
sudo install -d -m 0755 /opt/hrvst/releases /var/www/acme

# Code: InfinitumCorp/hrvst at the pinned commit. HRVST has no runtime dependencies, so no npm here.
REL=/opt/hrvst/releases/$SOURCE_SHA
if ! sudo test -f "$REL/src/server.ts"; then
  sudo test -f "$PKG" || { echo "[$NAME] $PKG is missing: run scripts/deploy.sh from the PC" >&2; exit 1; }
  sudo rm -rf "$REL.tmp" && sudo mkdir -p "$REL.tmp"
  sudo tar -xzf "$PKG" -C "$REL.tmp" --no-same-owner
  sudo test -f "$REL.tmp/src/server.ts" || { echo "[$NAME] package has no src/server.ts" >&2; exit 1; }
  sudo chown -R root:root "$REL.tmp" && sudo chmod -R a+rX,go-w "$REL.tmp"
  sudo mv "$REL.tmp" "$REL"
fi
sudo ln -sfn "$REL" /opt/hrvst/current
sudo rm -f "$PKG"
# shellcheck disable=SC2012
ls -1dt /opt/hrvst/releases/*/ | tail -n +4 | xargs -r sudo rm -rf
log "code $SOURCE_SHA"

# Service token for server-to-server calls: made here once, root-only, never printed or copied off.
if ! sudo test -f /etc/hrvst/api-token; then
  openssl rand -hex 32 | sudo tee /etc/hrvst/api-token >/dev/null
fi
sudo chmod 600 /etc/hrvst/api-token

# inf512-v1 master key for data at rest (512-bit key material; there is no "AES-512"):
# 64 random bytes hex, made here once, root-owned, never printed or copied off. The app and the
# nightly backup job read it through a root-installed 0400 copy in /run, like the API token.
INF512_LIB=/opt/hrvst/inf512
sudo rm -rf "$INF512_LIB.tmp" && sudo mkdir -p "$INF512_LIB.tmp"
sudo tar -xzf "/tmp/$NAME-inf512.tgz" -C "$INF512_LIB.tmp" --no-same-owner
sudo test -f "$INF512_LIB.tmp/third_party/inf512-v1/dist/src/index.js" \
  || { echo "[$NAME] inf512 payload has no vendored build" >&2; exit 1; }
sudo chown -R root:root "$INF512_LIB.tmp" && sudo chmod -R a+rX,go-w "$INF512_LIB.tmp"
sudo mv "$INF512_LIB.tmp" "$INF512_LIB"
sudo install -d -m 0700 /etc/hrvst
if ! sudo test -f /etc/hrvst/inf512.key; then
  openssl rand -hex 64 | sudo tee /etc/hrvst/inf512.key >/dev/null
fi
sudo chmod 600 /etc/hrvst/inf512.key

# Settings (no secrets). Billing is off: Stripe does not serve Russia. No AI or search providers are set,
# so nothing about Russian contributors leaves this server.
sudo tee /etc/hrvst/env >/dev/null <<EOF
NODE_ENV=production
PORT=$PORT
HRVST_DATA_FILE=/var/lib/hrvst/hrvst.json
CID_ISSUER=$CID_ISSUER
HRVST_CID_CLIENT=${HRVST_CID_CLIENT:-hrvst}
HRVST_BILLING=off
HRVST_RETURN_URL=https://$HOST/
EOF
sudo chmod 600 /etc/hrvst/env
for bad in AI_API_KEY OMNIROUTE_API_KEY BRAVE_SEARCH_API_KEY OPENCLAW_GATEWAY_TOKEN CONJURE_PRODUCT_KEY; do
  if sudo grep -q "^$bad=" /etc/hrvst/env; then echo "[$NAME] $bad must not be set on the Russia server" >&2; exit 1; fi
done

# The token is read from a root-only file into the service's environment at start, so it never sits in
# the unit file or the env file.
sudo tee /etc/systemd/system/hrvst.service >/dev/null <<'EOF'
[Unit]
Description=[HRVST] (Russia)
After=network-online.target
Wants=network-online.target

[Service]
User=hrvst
Group=hrvst
WorkingDirectory=/opt/hrvst/current
EnvironmentFile=/etc/hrvst/env
ExecStartPre=+/bin/sh -c 'install -m 0400 -o hrvst -g hrvst /etc/hrvst/api-token /run/hrvst-api-token; install -m 0400 -o hrvst -g hrvst /etc/hrvst/inf512.key /run/hrvst-inf512-key'
ExecStart=/bin/sh -c 'HRVST_API_TOKEN=$(cat /run/hrvst-api-token) INF512_KEY_FILE=/run/hrvst-inf512-key exec /usr/local/bin/node --experimental-strip-types src/server.ts'
Restart=always
RestartSec=2
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/hrvst /run
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF

# Nightly sealed copy of the data file: the raw data is piped through inf512-v1
# (vendored reference implementation, AES-256-GCM under a 512-bit master) so backups at
# /var/backups/hrvst are ciphertext at rest; the 00:00 UTC disk snapshot then carries only
# sealed copies. Plaintext that accumulated since the last run is wrapped on the way in;
# already-sealed input passes through byte-for-byte. 7 kept, root-only.
sudo tee /etc/systemd/system/hrvst-backup.service >/dev/null <<'EOF'
[Unit]
Description=[HRVST] (Russia) sealed data file backup (inf512-v1)

[Service]
Type=oneshot
ExecStart=+/bin/sh -c '
  set -eu
  f=/var/lib/hrvst/hrvst.json
  [ -f "$f" ] || exit 0
  install -m 0400 -o root -g root /etc/hrvst/inf512.key /run/hrvst-inf512-key-backup
  d=/var/backups/hrvst; out=$d/hrvst-$(date -u +%%Y%%m%%d).inf5
  INF512_KEY_FILE=/run/hrvst-inf512-key-backup node /opt/hrvst/inf512/scripts/lib/seal.mjs migrate \
    --product hrvst --purpose backup --id "$(date -u +%%Y%%m%%d)" < "$f" > "$out.tmp"
  chmod 0600 "$out.tmp"; mv "$out.tmp" "$out"
  rm -f /run/hrvst-inf512-key-backup
  find "$d" -name "hrvst-*.inf5" -mtime +7 -delete
  find "$d" -name "hrvst-*.json" -mtime +7 -delete'
EOF
sudo tee /etc/systemd/system/hrvst-backup.timer >/dev/null <<'EOF'
[Unit]
Description=Nightly [HRVST] (Russia) sealed data file backup

[Timer]
OnCalendar=*-*-* 23:40:00 UTC
Persistent=true

[Install]
WantedBy=timers.target
EOF
sudo systemctl daemon-reload
sudo systemctl enable --now hrvst-backup.timer >/dev/null 2>&1
sudo systemctl enable hrvst >/dev/null 2>&1
sudo systemctl restart hrvst
for _ in $(seq 1 30); do curl -fsS -o /dev/null "http://127.0.0.1:$PORT/healthz" 2>/dev/null && break; sleep 1; done
log "healthz: $(curl -s "http://127.0.0.1:$PORT/healthz")"

# This server's public IP (Yandex serves GCE-compatible metadata), to check DNS before asking for a cert.
MYIP=${SERVER_IP:-$(curl -fsS -m 5 -H 'Metadata-Flavor: Google' \
  http://169.254.169.254/computeMetadata/v1/instance/network-interfaces/0/access-configs/0/external-ip || true)}
CERT=/etc/letsencrypt/live/$HOST/fullchain.pem

proxy_block() { # $1 = listen/TLS lines, $2 = extra lines
  cat <<EOF
server {
$1
    server_name $HOST;
    server_tokens off;
    client_max_body_size 2M;
${2:-}
    location / {
        proxy_pass http://127.0.0.1:$PORT;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
}
write_http() {
  if sudo test -f "$CERT"; then
    sudo tee /etc/nginx/sites-available/default >/dev/null <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    server_tokens off;
    location /.well-known/acme-challenge/ { root /var/www/acme; }
    location / { return 301 https://\$host\$request_uri; }
}
EOF
  else
    # Before the certificate: HTTP serves only the ACME challenge, never personal data in the clear.
    sudo tee /etc/nginx/sites-available/default >/dev/null <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    server_tokens off;
    location /.well-known/acme-challenge/ { root /var/www/acme; }
    location / { return 503 "HTTPS is not set up yet\n"; }
}
EOF
  fi
}
write_http
sudo nginx -t -q && sudo systemctl reload nginx

resolves() {
  for _ in 1 2 3 4 5; do
    [ -n "$MYIP" ] && [ "$(getent ahostsv4 "$HOST" | awk '{print $1; exit}')" = "$MYIP" ] && return 0
    sleep 3
  done
  return 1
}
if ! resolves; then
  log "DNS for $HOST does not point at ${MYIP:-this server} yet; HTTPS skipped (HTTP answers 503)"
  exit 0
fi
if ! sudo test -f "$CERT"; then
  sudo certbot certonly --webroot -w /var/www/acme -d "$HOST" --non-interactive --agree-tos \
    --register-unsafely-without-email --quiet
fi
proxy_block "    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    ssl_certificate     $CERT;
    ssl_certificate_key /etc/letsencrypt/live/$HOST/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;" '    add_header Strict-Transport-Security "max-age=31536000" always;' \
  | sudo tee "/etc/nginx/sites-available/$NAME" >/dev/null
sudo ln -sf "/etc/nginx/sites-available/$NAME" "/etc/nginx/sites-enabled/$NAME"
write_http
sudo nginx -t -q && sudo systemctl reload nginx
printf '#!/bin/sh\nsystemctl reload nginx\n' | sudo tee /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh >/dev/null
sudo chmod +x /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh
log "https healthz: $(curl -s -o /dev/null -w '%{http_code}' --resolve "$HOST:443:127.0.0.1" "https://$HOST/healthz")"
