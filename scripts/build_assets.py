#!/usr/bin/env python3
"""
Builds all Discord Rich Presence PNG assets for rex-rpc:
  - assets/large/<key>.png   (512x512 rounded dark tile)
  - assets/small/<key>.png   (256x256 circular badge)
  - assets/README-banner.png (1280x380 project header banner)
"""

import io
import os
import urllib.request
from pathlib import Path
from PIL import Image, ImageDraw, ImageEnhance, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parent.parent
LARGE_DIR = ROOT / "assets" / "large"
SMALL_DIR = ROOT / "assets" / "small"
CACHE_DIR = Path(os.environ.get("TEMP", "/tmp")) / "rex_rpc_asset_cache"

TILE_BG = (20, 20, 24, 255)       # #141418
TILE_BORDER = (44, 44, 54, 255)   # #2c2c36 subtle edge for Discord dark cards
BANNER_BG = (15, 15, 18, 255)     # #0f0f12

LOBE = "https://unpkg.com/@lobehub/icons-static-png@latest/dark"

ICON_SOURCES = {
    "rex": [
        "https://www.superlogical.com/Icon@2x.webp",
        "https://www.superlogical.com/rex-apple-touch-icon.png",
    ],
    "antigravity": [
        f"{LOBE}/antigravity-color.png",
        f"{LOBE}/antigravity.png",
    ],
    "claude": [
        f"{LOBE}/claude-color.png",
    ],
    "copilot": [
        f"{LOBE}/githubcopilot.png",
    ],
    "grok": [
        f"{LOBE}/grok.png",
    ],
    "opencode": [
        f"{LOBE}/opencode.png",
        "https://opencode.ai/apple-touch-icon.png",
    ],
    "codex": [
        f"{LOBE}/openai.png",
    ],
    "gemini": [
        f"{LOBE}/gemini-color.png",
    ],
    "cursor": [
        f"{LOBE}/cursor.png",
    ],
    "amp": [
        f"{LOBE}/amp-color.png",
        "https://github.com/sourcegraph.png?size=512",
    ],
    "kiro": [
        f"{LOBE}/kiro-color.png",
        f"{LOBE}/kiro.png",
    ],
    "qwen": [
        f"{LOBE}/qwen-color.png",
    ],
    "crush": [
        f"{LOBE}/crush-color.png",
        f"{LOBE}/crush.png",
        "https://github.com/charmbracelet.png?size=512",
    ],
    "aider": [
        "https://aider.chat/assets/icons/apple-touch-icon.png",
        "https://github.com/Aider-AI.png?size=512",
    ],
    "droid": [
        f"{LOBE}/factory-color.png",
        f"{LOBE}/factory.png",
        "https://github.com/Factory-AI.png?size=512",
    ],
    "pi": [
        "https://raw.githubusercontent.com/badlogic/pi-mono/main/packages/coding-agent/assets/icon.png",
        "https://shittycodingagent.ai/apple-touch-icon.png",
        "https://shittycodingagent.ai/icon.png",
    ],
    "wsl": [
        r"local:C:\Program Files\WSL\wslsettings\Assets\wsl.ico",
    ],
}


def fetch_source(key: str, candidates: list[str]) -> Image.Image | None:
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    for idx, src in enumerate(candidates):
        if src.startswith("local:"):
            local_path = Path(src[len("local:"):])
            if local_path.exists():
                im = Image.open(local_path)
                # Pick highest-resolution frame in .ico
                if getattr(im, "format", "") == "ICO" and hasattr(im, "ico"):
                    sizes = im.ico.sizes()
                    best = max(sizes, key=lambda s: s[0] * s[1])
                    im = im.ico.getimage(best)
                return im.convert("RGBA")
            continue

        ext = src.split("?")[0].split(".")[-1]
        if ext not in ("png", "webp", "ico", "jpg", "jpeg"):
            ext = "img"
        cache_file = CACHE_DIR / f"{key}_{idx}.{ext}"
        try:
            if not cache_file.exists():
                req = urllib.request.Request(src, headers={"User-Agent": "Mozilla/5.0"})
                with urllib.request.urlopen(req, timeout=10) as resp:
                    cache_file.write_bytes(resp.read())
            im = Image.open(cache_file).convert("RGBA")
            return im
        except Exception:
            if cache_file.exists():
                cache_file.unlink(missing_ok=True)
            continue
    return None


def load_font(size: int, bold: bool = True) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = (
        [
            r"C:\Windows\Fonts\seguisb.ttf",
            r"C:\Windows\Fonts\segoeuib.ttf",
            r"C:\Windows\Fonts\arialbd.ttf",
            "/System/Library/Fonts/SFNS.ttf",
        ]
        if bold
        else [
            r"C:\Windows\Fonts\segoeui.ttf",
            r"C:\Windows\Fonts\arial.ttf",
            "/System/Library/Fonts/SFNS.ttf",
        ]
    )
    for p in candidates:
        if os.path.exists(p):
            return ImageFont.truetype(p, size=size)
    return ImageFont.load_default()


def draw_pi_glyph(size: int = 640) -> Image.Image:
    """Clean geometric Pi coding-agent glyph rendered at 4x supersampling."""
    ss = size * 2
    img = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    font = None
    for p in [
        r"C:\Windows\Fonts\cambriab.ttf",
        r"C:\Windows\Fonts\timesbd.ttf",
        r"C:\Windows\Fonts\segoeuib.ttf",
    ]:
        if os.path.exists(p):
            font = ImageFont.truetype(p, int(ss * 0.72))
            break
    if font is None:
        font = load_font(int(ss * 0.72), bold=True)
    d = ImageDraw.Draw(img)
    bbox = d.textbbox((0, 0), "π", font=font)
    w, h = bbox[2] - bbox[0], bbox[3] - bbox[1]
    x = (ss - w) // 2 - bbox[0]
    y = (ss - h) // 2 - bbox[1]
    # Crisp mint/cyan-white accent matching terminal coding aesthetic
    d.text((x, y), "π", font=font, fill=(110, 231, 183, 255))
    return img.resize((size, size), Image.Resampling.LANCZOS)


def draw_terminal_glyph(size: int = 640) -> Image.Image:
    """Clean vector-style `>_` prompt glyph rendered at 2x supersampling."""
    ss = size * 2
    img = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    stroke = int(ss * 0.095)
    # Chevron '>'
    x0, y0 = int(ss * 0.20), int(ss * 0.28)
    xm, ym = int(ss * 0.48), int(ss * 0.50)
    x1, y1 = int(ss * 0.20), int(ss * 0.72)
    color = (232, 234, 240, 255)
    accent = (129, 140, 248, 255)
    d.line([(x0, y0), (xm, ym)], fill=color, width=stroke, joint="curve")
    d.line([(xm, ym), (x1, y1)], fill=color, width=stroke, joint="curve")
    for pt in [(x0, y0), (xm, ym), (x1, y1)]:
        r = stroke // 2
        d.ellipse([pt[0] - r, pt[1] - r, pt[0] + r, pt[1] + r], fill=color)
    # Underscore '_'
    ux0, uy = int(ss * 0.54), int(ss * 0.72)
    ux1 = int(ss * 0.82)
    r = stroke // 2
    d.rounded_rectangle([ux0, uy - r, ux1, uy + r], radius=r, fill=accent)
    return img.resize((size, size), Image.Resampling.LANCZOS)


def has_meaningful_transparency(im: Image.Image) -> bool:
    alpha = im.getchannel("A")
    lo, _ = alpha.getextrema()
    return lo < 240


def prepare_glyph(raw: Image.Image, target_px: int, full_app_icon: bool = False) -> Image.Image:
    im = raw.convert("RGBA")
    if has_meaningful_transparency(im):
        bbox = im.getbbox()
        if bbox:
            im = im.crop(bbox)
        w, h = im.size
        scale = target_px / max(w, h)
        nw, nh = max(1, round(w * scale)), max(1, round(h * scale))
        return im.resize((nw, nh), Image.Resampling.LANCZOS)
    else:
        # Opaque square avatar: resize and apply smooth rounded-rect mask
        im = ImageOps.fit(im, (target_px, target_px), Image.Resampling.LANCZOS)
        ss = target_px * 4
        mask_hi = Image.new("L", (ss, ss), 0)
        md = ImageDraw.Draw(mask_hi)
        rad = int(ss * (0.22 if full_app_icon else 0.20))
        md.rounded_rectangle([0, 0, ss - 1, ss - 1], radius=rad, fill=255)
        mask = mask_hi.resize((target_px, target_px), Image.Resampling.LANCZOS)
        im.putalpha(mask)
        return im


def make_rounded_tile(glyph_src: Image.Image, size: int = 512, fill_ratio: float = 0.62, is_app_icon: bool = False) -> Image.Image:
    ss = size * 4
    radius = int(ss * 0.22)
    bg_hi = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    d = ImageDraw.Draw(bg_hi)
    d.rounded_rectangle(
        [4, 4, ss - 5, ss - 5],
        radius=radius,
        fill=TILE_BG,
        outline=TILE_BORDER,
        width=8,
    )
    tile = bg_hi.resize((size, size), Image.Resampling.LANCZOS)

    glyph_px = round(size * (0.78 if is_app_icon else fill_ratio))
    glyph = prepare_glyph(glyph_src, glyph_px, full_app_icon=is_app_icon)
    gx = (size - glyph.width) // 2
    gy = (size - glyph.height) // 2
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    layer.paste(glyph, (gx, gy), glyph)
    return Image.alpha_composite(tile, layer)


def make_circle_badge(glyph_src: Image.Image, size: int = 256, fill_ratio: float = 0.60, is_app_icon: bool = False) -> Image.Image:
    ss = size * 4
    bg_hi = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    d = ImageDraw.Draw(bg_hi)
    d.ellipse([4, 4, ss - 5, ss - 5], fill=TILE_BG, outline=TILE_BORDER, width=8)
    badge = bg_hi.resize((size, size), Image.Resampling.LANCZOS)

    glyph_px = round(size * (0.72 if is_app_icon else fill_ratio))
    glyph = prepare_glyph(glyph_src, glyph_px, full_app_icon=is_app_icon)
    gx = (size - glyph.width) // 2
    gy = (size - glyph.height) // 2
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    layer.paste(glyph, (gx, gy), glyph)
    return Image.alpha_composite(badge, layer)


def make_dimmed_idle(tile: Image.Image) -> Image.Image:
    r, g, b, a = tile.split()
    rgb = Image.merge("RGB", (r, g, b))
    rgb = ImageEnhance.Color(rgb).enhance(0.20)
    rgb = ImageEnhance.Brightness(rgb).enhance(0.58)
    dr, dg, db = rgb.split()
    return Image.merge("RGBA", (dr, dg, db, a))


def build_banner(tiles: dict[str, Image.Image]) -> Image.Image:
    W, H = 1280, 380
    banner = Image.new("RGBA", (W, H), BANNER_BG)
    d = ImageDraw.Draw(banner)

    # Subtle outer frame
    d.rounded_rectangle([16, 16, W - 17, H - 17], radius=28, outline=(36, 36, 46, 255), width=2)

    # Left: Rex hero tile
    rex_tile = tiles["rex"].resize((156, 156), Image.Resampling.LANCZOS)
    banner.paste(rex_tile, (76, 68), rex_tile)

    # Title & subtitle
    title_font = load_font(62, bold=True)
    sub_font = load_font(26, bold=False)
    d.text((262, 82), "rex-rpc", font=title_font, fill=(244, 245, 248, 255))
    d.text(
        (264, 160),
        "Discord Rich Presence for Rex — AI coding agents, WSL, shells & idle state",
        font=sub_font,
        fill=(160, 164, 178, 255),
    )

    # Bottom row of featured agent & WSL tiles
    showcase = [
        "antigravity",
        "claude",
        "copilot",
        "grok",
        "opencode",
        "pi",
        "codex",
        "gemini",
        "cursor",
        "crush",
        "aider",
        "wsl",
    ]
    icon_sz = 68
    gap = 18
    total_w = len(showcase) * icon_sz + (len(showcase) - 1) * gap
    start_x = (W - total_w) // 2
    y = 262
    for i, key in enumerate(showcase):
        if key in tiles:
            t = tiles[key].resize((icon_sz, icon_sz), Image.Resampling.LANCZOS)
            x = start_x + i * (icon_sz + gap)
            banner.paste(t, (x, y), t)

    return banner


def main() -> None:
    LARGE_DIR.mkdir(parents=True, exist_ok=True)
    SMALL_DIR.mkdir(parents=True, exist_ok=True)

    raw_glyphs: dict[str, tuple[Image.Image, bool, str]] = {}

    for key, candidates in ICON_SOURCES.items():
        im = fetch_source(key, candidates)
        if im is not None:
            is_app = key == "rex"
            raw_glyphs[key] = (im, is_app, "fetched")
        elif key == "pi":
            raw_glyphs[key] = (draw_pi_glyph(), False, "generated-pi")
        else:
            print(f"WARNING: fallback terminal glyph used for {key}")
            raw_glyphs[key] = (draw_terminal_glyph(), False, "fallback")

    raw_glyphs["terminal"] = (draw_terminal_glyph(), False, "generated-terminal")

    large_tiles: dict[str, Image.Image] = {}
    for key, (glyph, is_app, src_note) in sorted(raw_glyphs.items()):
        large = make_rounded_tile(glyph, size=512, is_app_icon=is_app)
        small = make_circle_badge(glyph, size=256, is_app_icon=is_app)
        large.save(LARGE_DIR / f"{key}.png", optimize=True)
        small.save(SMALL_DIR / f"{key}.png", optimize=True)
        large_tiles[key] = large
        print(f"Built {key:14s} ({src_note})")

    # Build rex-idle from rex
    idle_large = make_dimmed_idle(large_tiles["rex"])
    idle_small = make_dimmed_idle(Image.open(SMALL_DIR / "rex.png").convert("RGBA"))
    idle_large.save(LARGE_DIR / "rex-idle.png", optimize=True)
    idle_small.save(SMALL_DIR / "rex-idle.png", optimize=True)
    large_tiles["rex-idle"] = idle_large
    print("Built rex-idle       (dimmed from rex)")

    banner = build_banner(large_tiles)
    banner.save(ROOT / "assets" / "README-banner.png", optimize=True)
    print("Built README-banner.png")


if __name__ == "__main__":
    main()
