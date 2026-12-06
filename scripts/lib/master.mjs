// inf512-v1 master-key loading for [HRVST] Russia tooling.
// The master key is 64 random bytes (512 bits of key material) supplied as hex
// in INF512_MASTER_KEY or in a 0600 file pointed at by INF512_KEY_FILE.
// There is no "AES-512"; see third_party/inf512-v1/SECURITY-ENCRYPTION.md.
import { readFileSync } from "node:fs";

const HEX_RE = /^[0-9a-fA-F]+$/;

/** Fail loudly unless a 64-byte (>=128 hex char) master is available. Returns lowercase hex. */
export function loadMasterHex({
  envKey = process.env.INF512_MASTER_KEY,
  file = process.env.INF512_KEY_FILE,
} = {}) {
  let k = envKey && String(envKey).trim();
  if (!k && file) k = readFileSync(file, "utf8").trim();
  if (!k) {
    throw new Error("inf512: no master key: set INF512_MASTER_KEY (64-byte hex) or INF512_KEY_FILE");
  }
  if (!HEX_RE.test(k) || k.length < 128 || k.length % 2 !== 0) {
    throw new Error(`inf512: INF512 master key must be >=64 bytes of even-length hex, got ${k.length} chars`);
  }
  return k.toLowerCase();
}
