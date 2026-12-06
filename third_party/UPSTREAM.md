# Vendored: InfinitumCorp/infinitum-crypto @ feat/inf512-v1

- Repo: https://github.com/InfinitumCorp/infinitum-crypto (branch `feat/inf512-v1`)
- Upstream commit: `6d7b7751354059ee594cf3635e9cdf07780da371`
- Vendored: `src/`, `vectors/`, `README.md`, `SECURITY-ENCRYPTION.md` — **byte-identical**
  (`git archive HEAD src vectors README.md SECURITY-ENCRYPTION.md`), no local modifications.
- Vectors are the contract; envelope bytes are frozen. Do not edit anything under
  `third_party/inf512-v1/src/` or `vectors/` locally.
- The `dist/` build output and `node_modules/` are not vendored (upstream gitignores both); tests
  compile with `tsc --project third_party/inf512-v1.tsconfig.json` at CI time.
