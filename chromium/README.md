# //drift

Drift's engine inside Chromium's tree (docs/chromium-engine.md). `scripts/build-chromium.sh`
links this folder into the checkout as `src/drift` and applies `patches/` over the release tag.

- `patches/`: changes to Chromium itself that Drift can't make from here, as a `git am` series.
  Ported one at a time from `scripts/cef-patches/` as each is needed, checked against the release first.
