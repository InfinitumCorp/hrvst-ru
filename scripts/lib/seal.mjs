// inf512-v1 sealing for [HRVST] Russia artifacts (backups, key files, config).
//
// Record/file material is sealed with AES-256-GCM under a 512-bit master via the
// vendored reference implementation in third_party/inf512-v1 — never hand-rolled.
// Envelope (frozen): "INF5" | ver | alg | kdf | flags | salt(32) | nonce(12) | ct | tag(16).
// The info string binds product + purpose + per-file id, so envelopes are not
// interchangeable across purposes.
//
// CLI:
//   node scripts/lib/seal.mjs seal    <in >out  --product hrvst --purpose backup --id <id>
//   node scripts/lib/seal.mjs open    <in >out  --product hrvst --purpose backup --id <id>
//   node scripts/lib/seal.mjs migrate <in >out  --product hrvst --purpose backup --id <id>   # legacy -> sealed
// Reads INF512_MASTER_KEY or INF512_KEY_FILE; exits non-zero with a clear error when absent.
import { loadMasterHex } from "./master.mjs";

const N = await import(new URL("../../third_party/inf512-v1/dist/src/index.js", import.meta.url));

function parseArgs(argv) {
  const out = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--") { out._.push(...argv.slice(i + 1)); break; }
    if (argv[i].startsWith("--")) out[argv[i].slice(2)] = argv[++i] ?? "";
    else out._.push(argv[i]);
  }
  return out;
}

function info(a, purposeDefault) {
  const product = a.product ?? "hrvst";
  const purpose = a.purpose ?? purposeDefault;
  const id = a.id ?? "";
  if (!product || !purpose || !id) {
    throw new Error("inf512: --product, --purpose and --id are all required");
  }
  return N.infoString(product, purpose, id);
}

async function readStdin() {
  const chunks = [];
  for await (const c of process.stdin) chunks.push(c);
  return new Uint8Array(Buffer.concat(chunks));
}

const purposeByMode = { seal: "artifact", open: "artifact", migrate: "artifact" };

const [mode] = process.argv.slice(2);
if (!mode || !(mode in purposeByMode)) {
  console.error("usage: node scripts/lib/seal.mjs seal|open|migrate [--product p] [--purpose p] --id id");
  process.exit(64);
}
try {
  const masterHex = loadMasterHex();
  const master = new Uint8Array(Buffer.from(masterHex, "hex"));
  const args = parseArgs(process.argv.slice(3));
  const inf = info(args, purposeByMode[mode]);
  const data = await readStdin();
  let env;
  if (mode === "seal") env = N.sealGcm(master, inf, data);
  else if (mode === "migrate") env = N.migrateToGcm(master, inf, data); // leaves INF5 input untouched
  else env = N.openGcm(master, inf, data); // throws Inf5Error on tamper/wrong key
  process.stdout.write(Buffer.from(env));
} catch (e) {
  console.error(`inf512 ${mode}: ${e?.message ?? e}`);
  process.exit(1);
}
