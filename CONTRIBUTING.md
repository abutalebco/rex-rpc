# Contributing to rex-rpc

Thanks for helping improve **rex-rpc**!

## Running Checks Locally

All pull requests are validated automatically by GitHub Actions across **Linux**, **macOS**, and **Windows**:

```sh
# 1. Run unit & regression tests (via Rex or standalone Lua 5.1 / LuaJIT)
rex do tests/run_tests.lua

# 2. Verify icon dimensions (512x512 large, 256x256 small RGBA) & secret hygiene
python scripts/verify_assets.py
```

## Adding a New Coding Agent

1. **Add detection rules** in [`rex-rpc/detect.lua`](rex-rpc/detect.lua) inside `M.AGENTS`:
   - `bins`: executable names (without `.exe` / `.cmd`).
   - `packages`: Lua pattern matches for Node/Bun/Python script paths (escape `-` as `%-`).
   - `titles`: Lua pattern matches for terminal OSC titles.
2. **Add brand icon source** in [`scripts/build_assets.py`](scripts/build_assets.py) under `ICON_SOURCES` and run:
   ```sh
   python scripts/build_assets.py
   ```
   This generates a normalized `512×512` dark rounded tile (`assets/large/<key>.png`) and `256×256` circular badge (`assets/small/<key>.png`).
3. **Verify** with `rex do tests/run_tests.lua` and `python scripts/verify_assets.py` (every entry in `M.AGENTS` is automatically tested!).

## Runtime & Security Guidelines

- **Lua 5.1 compatibility**: Rex embeds Lua 5.1 with `bit`, `utf8`, `buffer`, and `string.pack` / `string.unpack`. Avoid Lua 5.2+ syntax (`goto`, `//`, bitwise operators).
- **Never commit `settings.json` or Application IDs**: Discord Application IDs belong strictly in user-local `settings.json` configured via **`Discord RPC: Setup & Configure`**.
