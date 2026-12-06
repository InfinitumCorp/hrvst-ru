// Negative paths: tamper, wrong key, wrong info, malformed headers, XTS edge rules.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as N from "../third_party/inf512-v1/src/node.js";
import * as F from "../third_party/inf512-v1/src/format.js";

const here = new URL(".", import.meta.url).pathname.replace(/^\/(?=[A-Za-z]:)/, "");
const V = JSON.parse(readFileSync(`${here}../../third_party/inf512-v1/vectors/inf512-v1.json`, "utf8"));
const h = (s: string) => new Uint8Array(Buffer.from(s, "hex"));
const master = N.randomMaster();
const info = F.infoString("hrvst", "test", "id-1");
const pt = new TextEncoder().encode("harvest records must survive tampering");

for (const [name, seal, open] of [
  ["gcm", (m: Uint8Array, i: string) => N.sealGcm(m, i, pt), N.openGcm],
  ["xts", (m: Uint8Array, i: string) => N.sealXts(m, i, pt, N.tweakFromSector(7n)), N.openXts],
] as const) {
  test(`${name}: round-trip then tamper at several offsets fails`, () => {
    const e = seal(master, info);
    assert.deepEqual(open(master, info, e), pt);
    for (const i of [0, 4, 5, 10, 40, Math.floor(e.length / 2), e.length - 1]) {
      const t = e.slice(); t[i] ^= 0x01;
      assert.throws(() => open(master, info, t), F.Inf5Error, `tamper byte ${i} must fail`);
    }
  });
  test(`${name}: wrong key and wrong info fail`, () => {
    const e = seal(master, info);
    assert.throws(() => open(N.randomMaster(), info, e), F.Inf5Error);
    assert.throws(() => open(master, `${info}x`, e), F.Inf5Error);
    // different purpose/id binding = different subkey
    assert.throws(() => open(master, F.infoString("hrvst", "other", "id-1"), e), F.Inf5Error);
  });
}

test("malformed envelopes rejected", () => {
  assert.throws(() => F.parseHeader(new Uint8Array(7)), F.Inf5Error);            // short
  assert.throws(() => F.parseHeader(new Uint8Array(8).fill(0x41)), F.Inf5Error); // bad magic
  const bad = F.header(F.ALG_GCM); bad[4] = 9;                                   // version
  assert.throws(() => F.parseHeader(bad), F.Inf5Error);
  const badAlg = F.header(3);                                                    // unknown alg
  assert.throws(() => F.parseHeader(badAlg), F.Inf5Error);
});

test("XTS: equal halves and <16-byte payloads rejected; GCM accepts tiny payloads", () => {
  if (V.negative.xtsEqualHalvesKey) {
    assert.throws(() => N.assertXtsHalvesDiffer(h(V.negative.xtsEqualHalvesKey)), F.Inf5Error);
  }
  if (V.negative.shortMasterKey) {
    assert.throws(() => N.sealGcm(h(V.negative.shortMasterKey), info, pt), F.Inf5Error);
  }
  assert.throws(() => N.sealXts(master, info, new Uint8Array(15), N.tweakFromSector(1n)), F.Inf5Error);
  N.sealGcm(master, info, new Uint8Array(1)); // fine
});

test("info components may not contain '|'", () => {
  assert.throws(() => F.infoString("hrvst", "a|b", "c"));
});

test("node and web GCM paths agree on fresh random envelopes (parity)", async () => {
  const W = await import("../third_party/inf512-v1/src/web.js");
  for (const data of [new Uint8Array(0), pt, crypto.getRandomValues(new Uint8Array(1000))]) {
    const salt = crypto.getRandomValues(new Uint8Array(32));
    const nonce = crypto.getRandomValues(new Uint8Array(12));
    const eN = N.sealGcm(master, info, data, { salt, nonce });
    const eW = await W.sealGcm(master, info, data, { salt, nonce });
    assert.deepEqual(eW, eN);
    assert.deepEqual(await W.openGcm(master, info, eN), data);
  }
});
