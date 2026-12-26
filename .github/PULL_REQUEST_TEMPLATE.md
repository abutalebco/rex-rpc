## Summary

<!-- Briefly describe what this PR adds or fixes. -->

## Checklist

- [ ] Code targets **Lua 5.1** (Rex's embedded Lua runtime — no Lua 5.3+ operators like `//` or `&`).
- [ ] `rex do tests/run_tests.lua` (or `lua5.1 tests/run_tests.lua`) passes.
- [ ] `python scripts/verify_assets.py` passes (no hardcoded Discord Application IDs or `settings.json`).
- [ ] If adding a new coding agent or tool:
  - [ ] Added agent rule (`key`, `label`, `icon`, `bins`, `packages`, `titles`) in `rex-rpc/detect.lua`.
  - [ ] Generated both `assets/large/<icon>.png` (`512x512` RGBA) and `assets/small/<icon>.png` (`256x256` RGBA) via `python scripts/build_assets.py`.

## Tested On

- [ ] Windows (Rex for Windows)
- [ ] macOS (Rex for Mac)
