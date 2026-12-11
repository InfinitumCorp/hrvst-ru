// Encrypt a text secret (e.g. the server API token) as an INF5 GCM envelope, base64-wrapped,
// so it can sit in a config file without being plaintext on disk.
//
//   node scripts/lib/keyfile.mjs wrap  <plain >b64env   --product hrvst --purpose api-token --id api
//   node scripts/lib/keyfile.mjs unwrap <b64env >plain  --product hrvst --purpose api-token --id api
// Fails loudly when INF512_MASTER_KEY / INF512_KEY_FILE is missing.
import { loadMasterHex } from "./master.mjs";

const N = await import(new URL("../../third_party/inf512-v1/dist/src/index.js", import.meta.url));

const [mode] = process.argv.slice(2);
if (mode !== "wrap" && mode !== "unwrap") {
  console.error("usage: node scripts/lib/keyfile.mjs wrap|unwrap [--product p] [--purpose p] --id id");
  process.exit(64);
}
try {
  const master = new Uint8Array(Buffer.from(loadMasterHex(), "hex"));
  const a = process.argv.slice(3);
  const get = (k, d) => (a.includes(`--${k}`) ? a[a.indexOf(`--${k}`) + 1] ?? d : d);
  const info = N.infoString(get("product", "hrvst"), get("purpose", "api-token"), get("id", "api"));
  const chunks = [];
  for await (const c of process.stdin) chunks.push(c);
  const raw = Buffer.concat(chunks);
  if (mode === "wrap") {
    process.stdout.write(Buffer.from(N.sealGcm(master, info, new Uint8Array(raw))).toString("base64"));
  } else {
    const env = new Uint8Array(Buffer.from(raw.toString("utf8").trim(), "base64"));
    process.stdout.write(Buffer.from(N.openGcm(master, info, env)));
  }
} catch (e) {
  console.error(`inf512 keyfile ${mode}: ${e?.message ?? e}`);
  process.exit(1);
}
