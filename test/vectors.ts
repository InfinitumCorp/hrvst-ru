// Locates the frozen vectors wherever the tests are compiled to.
//
// CI compiles the tests into dist-test/, so a fixed "../third_party" from import.meta.url points inside the
// build output. Walk up from here to the source tree instead of assuming a depth.
import { existsSync, readFileSync } from "node:fs";

const here = new URL(".", import.meta.url).pathname.replace(/^\/(?=[A-Za-z]:)/, "");

export function vectorsPath(): string {
  let dir = here;
  for (let depth = 0; depth < 6; depth++) {
    const candidate = `${dir}third_party/inf512-v1/vectors/inf512-v1.json`;
    if (existsSync(candidate)) return candidate;
    dir = `${dir}../`;
  }
  throw new Error(`vectors not found above ${here}`);
}

export function readVectors(): unknown {
  return JSON.parse(readFileSync(vectorsPath(), "utf8"));
}
