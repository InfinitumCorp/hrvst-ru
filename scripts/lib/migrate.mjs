// One-shot migration for [HRVST] Russia: wrap legacy plaintext artifacts in inf512-v1 envelopes.
//
//   node scripts/lib/migrate.mjs <plaintext-file> <sealed-out> --product hrvst --purpose backup --id <id>
//
// Uses migrateToGcm(): input that already starts with a valid INF5 header is copied through
// unchanged, so re-running is safe. Fails loudly without a master key.
import { readFileSync, writeFileSync } from "node:fs";
import { loadMasterHex } from "./master.mjs";

const N = await import(new URL("../../third_party/inf512-v1/dist/src/index.js", import.meta.url));

const [src, dst] = process.argv.slice(2);
if (!src || !dst) {
  console.error("usage: node scripts/lib/migrate.mjs <in> <out> [--product p] [--purpose p] --id id");
  process.exit(64);
}
try {
  const master = new Uint8Array(Buffer.from(loadMasterHex(), "hex"));
  const a = process.argv.slice(4);
  const get = (k, d) => (a.includes(`--${k}`) ? a[a.indexOf(`--${k}`) + 1] ?? d : d);
  const info = N.infoString(get("product", "hrvst"), get("purpose", "backup"), get("id", "legacy"));
  const data = new Uint8Array(readFileSync(src));
  writeFileSync(dst, Buffer.from(N.migrateToGcm(master, info, data)), { mode: 0o600 });
} catch (e) {
  console.error(`inf512 migrate: ${e?.message ?? e}`);
  process.exit(1);
}
