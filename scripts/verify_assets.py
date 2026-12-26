#!/usr/bin/env python3
"""
CI verification script for rex-rpc assets and repository hygiene:
1. Extracts every icon key referenced in rex-rpc/detect.lua + core icons
   (rex, rex-idle, wsl, terminal) and verifies both:
     - assets/large/<key>.png  == 512x512 RGBA PNG
     - assets/small/<key>.png  == 256x256 RGBA PNG
2. Verifies assets/README-banner.png exists and is a valid PNG.
3. Ensures no user settings.json or hardcoded Discord Application IDs are committed.
"""

import re
import subprocess
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
DETECT_LUA = ROOT / "rex-rpc" / "detect.lua"
LARGE_DIR = ROOT / "assets" / "large"
SMALL_DIR = ROOT / "assets" / "small"

errors: list[str] = []


def fail(msg: str) -> None:
    errors.append(msg)
    print(f"  [FAIL] {msg}")


def ok(msg: str) -> None:
    print(f"  [PASS] {msg}")


def check_png(path: Path, expected_size: tuple[int, int] | None = None) -> None:
    if not path.exists():
        fail(f"Missing asset file: {path.relative_to(ROOT)}")
        return
    try:
        with Image.open(path) as im:
            im.verify()
        with Image.open(path) as im:
            if im.format != "PNG":
                fail(f"{path.relative_to(ROOT)}: expected PNG format, got {im.format}")
                return
            if expected_size and im.size != expected_size:
                fail(f"{path.relative_to(ROOT)}: expected {expected_size[0]}x{expected_size[1]}, got {im.size[0]}x{im.size[1]}")
                return
            if expected_size and im.mode != "RGBA":
                fail(f"{path.relative_to(ROOT)}: expected RGBA mode, got {im.mode}")
                return
    except Exception as exc:
        fail(f"{path.relative_to(ROOT)}: invalid image ({exc})")


def main() -> int:
    print("Verifying rex-rpc brand assets and repository hygiene...")

    detect_src = DETECT_LUA.read_text(encoding="utf-8")
    agent_icons = sorted(set(re.findall(r'icon\s*=\s*"([a-z0-9_-]+)"', detect_src)))
    if len(agent_icons) < 15:
        fail(f"Expected >= 15 agent icons in detect.lua, found {len(agent_icons)}")
    else:
        ok(f"Found {len(agent_icons)} agent icons declared in rex-rpc/detect.lua")

    required_keys = sorted(set(agent_icons) | {"rex", "rex-idle", "wsl", "terminal"})
    for key in required_keys:
        check_png(LARGE_DIR / f"{key}.png", (512, 512))
        check_png(SMALL_DIR / f"{key}.png", (256, 256))

    if not errors:
        ok(f"All {len(required_keys)} large (512x512) and small (256x256) RGBA icons verified")

    check_png(ROOT / "assets" / "README-banner.png", None)
    ok("Verified assets/README-banner.png")

    # Ensure settings.json is never tracked in git
    git_files = subprocess.run(
        ["git", "ls-files"],
        cwd=ROOT,
        text=True,
        capture_output=True,
        check=False,
    ).stdout.splitlines()

    for tracked in git_files:
        if tracked.endswith("settings.json") or "/state/" in tracked.replace("\\", "/"):
            fail(f"Sensitive/runtime file must not be tracked in git: {tracked}")
        if tracked.endswith(".lua") and not tracked.startswith("tests/"):
            text = (ROOT / tracked).read_text(encoding="utf-8")
            # Guard against accidentally hardcoding a real Discord App ID in client_id = "..."
            m = re.search(r'client_id\s*=\s*["\'](\d{17,21})["\']', text)
            if m:
                fail(f"{tracked}: contains a hardcoded Discord Application ID ({m.group(1)[:4]}...)")

    if not errors:
        ok("Secret & git tracking hygiene verified (no settings.json or hardcoded App IDs)")
        print("\nAll asset & hygiene checks passed!")
        return 0

    print(f"\nVerification failed with {len(errors)} error(s).")
    return 1


if __name__ == "__main__":
    sys.exit(main())
