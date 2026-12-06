// inf512-v1 known-answer vectors: everything in vectors/inf512-v1.json must reproduce exactly.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as N from "../third_party/inf512-v1/src/node.js";
import * as W from "../third_party/inf512-v1/src/web.js";
import * as F from "../third_party/inf512-v1/src/format.js";

const here = new URL(".", import.meta.url).pathname.replace(/^\/(?=[A-Za-z]:)/, "");
const V = JSON.parse(readFileSync(`${here}../../third_party/inf512-v1/vectors/inf512-v1.json`, "utf8"));
const h = (s: string) => new Uint8Array(Buffer.from(s, "hex"));
const x = (b: Uint8Array) => Buffer.from(b).toString("hex");

test("format constants are frozen", () => {
  assert.equal(V.format, F.FORMAT_ID);
  assert.equal(F.HEADER_LEN, 8);
  assert.equal(x(F.header(F.ALG_GCM)), "494e463501010100");
  assert.equal(x(F.header(F.ALG_XTS)), "494e463501020100");
});

test("sha512 / hmac / hkdf vectors", () => {
  for (const v of V.sha512) assert.equal(x(N.sha512(h(v.input))), v.digest);
  for (const v of V.hmacSha512) assert.equal(x(N.hmacSha512(h(v.key), h(v.data))), v.mac);
  for (const v of V.hkdfSha512) assert.equal(x(N.hkdfSha512(h(v.master), h(v.salt), v.info, v.length)), v.okm);
});

test("gcm envelopes (node and web paths byte-identical to vectors)", async () => {
  for (const v of V.gcm) {
    const o = { salt: h(v.salt), nonce: h(v.nonce) };
    const eN = N.sealGcm(h(v.master), v.info, h(v.plaintext), o);
    const eW = await W.sealGcm(h(v.master), v.info, h(v.plaintext), o);
    assert.equal(x(eN), v.envelope);
    assert.equal(x(eW), v.envelope);
    assert.equal(x(N.openGcm(h(v.master), v.info, h(v.envelope))), v.plaintext);
    assert.equal(x(await W.openGcm(h(v.master), v.info, h(v.envelope))), v.plaintext);
  }
});

test("xts raw + sealed envelope vectors", () => {
  const r = V.xtsRaw[0];
  assert.equal(x(N.xtsRaw(h(r.key), h(r.tweak), h(r.plaintext), true)), r.ciphertext);
  assert.equal(x(N.xtsRaw(h(r.key), h(r.tweak), h(r.ciphertext), false)), r.plaintext);
  for (const v of V.xtsEnvelope) {
    assert.equal(x(N.sealXts(h(v.master), v.info, h(v.plaintext), h(v.tweak), { salt: h(v.salt) })), v.envelope);
    assert.equal(x(N.openXts(h(v.master), v.info, h(v.envelope))), v.plaintext);
  }
});

test("argon2id master derivation vector", () => {
  const a = V.argon2idMaster[0];
  const m = N.argon2idMaster(h(a.password), h(a.salt), a.info,
    { memory: a.memoryKiB, passes: a.passes, parallelism: a.parallelism });
  assert.equal(x(m), a.master);
});
