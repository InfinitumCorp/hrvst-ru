#!/bin/bash
# inf512-v1 key handling for the [HRVST] Russia server scripts.
#
# The master key is 64 random bytes = 512 bits of key material (the house name is
# inf512-v1; there is no such thing as "AES-512"). All actual sealing/verifying is
# done by node script/lib/*.mjs on top of the vendored reference implementation in
# third_party/inf512-v1/ — node is installed by setup.sh before this file is used.
# Every consumer fails loudly when no key material can be loaded.

INF512_KEY_FILE=/etc/hrvst/inf512.key   # 64 random bytes hex, 0600 root:root
INF512_MIN_HEX=128                      # 64 bytes as hex

# Print $1 if it looks like >=64-byte hex key material, else fail loudly.
inf512_require_master() {
  local k="${1:-}"
  [ -n "$k" ] || { echo "inf512: INF512_MASTER_KEY is required but not set" >&2; return 1; }
  [ ${#k} -ge $INF512_MIN_HEX ] || { echo "inf512: INF512_MASTER_KEY must be >= $INF512_MIN_HEX hex chars (64 bytes)" >&2; return 1; }
  printf '%s' "$k" | tr 'A-F' 'a-f' | grep -Eq '^[0-9a-f]{128,}$' \
    || { echo "inf512: INF512_MASTER_KEY must be pure lowercase-ready hex" >&2; return 1; }
}

# Print the key material from $INF512_KEY_FILE (trimmed); fail loudly if absent/too short.
inf512_load_master() {
  [ -r "${INF512_KEY_FILE}" ] || { echo "inf512: $INF512_KEY_FILE missing/not readable" >&2; return 1; }
  local k; k=$(tr -d ' \n\r' < "$INF512_KEY_FILE")
  inf512_require_master "$k" && printf '%s\n' "$k"
}
