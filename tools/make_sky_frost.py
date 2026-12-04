#!/usr/bin/env python3
"""Makes the Sky theme's four photos (App/Assets.xcassets/SkyDawn|SkyDay|SkyDusk|SkyNight.dataset/sky.jpg) from the
cleaned originals in art/sky/clean, at a frost strength.

    python3 -I tools/make_sky_frost.py [light|frosted|heavy|none] [--out DIR]

Without --out it writes straight into the asset catalog (the app ships "light"); with --out, into DIR/<level>/.

The art (2026-12-04): Josh made the four skies with Nano Banana (Google Gemini) and saved them as ~/Downloads/sky-dawn,
-day, -dusk, -night.png (768 × 1376). Claude made copies with the generator's star mark (at about x 624-672, y 1232-1282)
filled with nearby clouds from the same picture (`remove_mark`, kept here for a fresh export from the originals:
`--from-originals`), then: Lanczos 2x to 1536 × 2752, Gaussian blur, a little less contrast, fine mono grain against
banding, JPEG q88. Josh asked for the frost ("put it behind like frosted glass") because the 768-pixel source looked
soft at full screen. The grain is random on each run (it looks the same). The app grades each photo once more when it
loads it (App/Sky.swift, SkyArt), so text stays at 4.5:1 or better over any of them.
"""
import os
import random
import sys

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCENES = ("dawn", "day", "dusk", "night")
# blur radius (px at 1536 wide), grain sigma, contrast
LEVELS = {"none": (0, 0, 1.0), "light": (6, 2.2, 0.97), "frosted": (14, 3.0, 0.93), "heavy": (28, 3.4, 0.9)}


def remove_mark(im, cx=648, cy=1257, r=34, dx=-78):
    """The generator's star mark, covered with the clouds just left of it (feathered edge)."""
    patch = im.crop((cx - r + dx, cy - r, cx + r + dx, cy + r))
    mask = Image.new("L", (2 * r, 2 * r), 0)
    ImageDraw.Draw(mask).ellipse((6, 6, 2 * r - 6, 2 * r - 6), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(5))
    out = im.copy()
    out.paste(patch, (cx - r, cy - r), mask)
    return out


def grain(im, sigma, seed):
    random.seed(seed)
    n = Image.effect_noise(im.size, sigma).convert("RGB")
    return ImageChops.add(im, n, scale=1.0, offset=-128)


def main():
    args = sys.argv[1:]
    level = next((a for a in args if a in LEVELS), "light")      # what ships since 2026-12-04 afternoon
    out = args[args.index("--out") + 1] if "--out" in args else None
    blur, gr, contrast = LEVELS[level]
    for s in SCENES:
        if "--from-originals" in args:
            clean = remove_mark(Image.open(os.path.expanduser(f"~/Downloads/sky-{s}.png")).convert("RGB"))
            clean.save(os.path.join(ROOT, "art/sky/clean", f"sky-{s}.png"))
        else:
            clean = Image.open(os.path.join(ROOT, "art/sky/clean", f"sky-{s}.png")).convert("RGB")
        im = clean.resize((1536, 2752), Image.LANCZOS)
        if blur:
            im = im.filter(ImageFilter.GaussianBlur(blur))
        if contrast != 1.0:
            im = ImageEnhance.Contrast(im).enhance(contrast)
        if gr:
            im = grain(im, gr, seed=hash((s, level)) & 0xFFFF)
        if out:
            os.makedirs(os.path.join(out, level), exist_ok=True)
            path = os.path.join(out, level, f"sky-{s}.jpg")
        else:
            path = os.path.join(ROOT, "App/Assets.xcassets", f"Sky{s.capitalize()}.dataset", "sky.jpg")
        im.save(path, quality=88, subsampling=0, optimize=True, progressive=True)
        print(level, s, os.path.getsize(path) // 1024, "KB ->", os.path.relpath(path, ROOT))


if __name__ == "__main__":
    main()
