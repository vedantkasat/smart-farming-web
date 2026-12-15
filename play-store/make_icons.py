"""Draws the app icon in the Furrow colours and writes every size the app and
the Play listing need. Run from the repo root:  python3 play-store/make_icons.py

Writes:
  flutter_app/android/app/src/main/res/mipmap-*/ic_launcher.png   (legacy icon)
  flutter_app/android/app/src/main/res/mipmap-*/ic_launcher_foreground.png (adaptive)
  flutter_app/android/app/src/main/res/mipmap-*/ic_launcher_monochrome.png (themed icons)
  flutter_app/web/icons/*.png, flutter_app/web/favicon.png
  play-store/art/icon-512.png  (Play listing icon, 512 x 512, no transparency)
  play-store/art/feature-graphic.png  (Play feature graphic, 1024 x 500)
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
PAPER = (245, 241, 234)
INK = (20, 17, 15)
GREEN = (36, 110, 58)
HEDGE = (51, 115, 68)
ACCENT = (252, 107, 51)
S = 2048  # drawing size; every output is a downscale of this


def bezier(p0, p1, p2, p3, n=64):
    out = []
    for i in range(n + 1):
        t = i / n
        u = 1 - t
        out.append((
            u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0],
            u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1],
        ))
    return out


def motif(scale, mono=False):
    """The leaf, its vein, a water drop and two furrows, on a transparent square.
    scale is the share of the square the motif spans (adaptive icons need ~0.6)."""
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    k = S * scale / 1000.0
    ox = oy = S * (1 - scale) / 2

    def P(x, y):
        return (ox + x * k, oy + y * k)

    leaf_c = INK if mono else GREEN
    vein_c = (0, 0, 0, 0) if mono else PAPER
    drop_c = INK if mono else ACCENT
    soil_c = INK

    # Leaf: tip at upper right, stem at lower left, tilted 45 degrees.
    tip, base = (800, 130), (300, 640)
    upper = bezier(base, (230, 380), (500, 110), tip)
    lower = bezier(tip, (840, 380), (600, 690), base)
    d.polygon([P(*p) for p in upper + lower[1:]], fill=leaf_c)
    # Stem (outside the leaf), then the midrib and side veins in paper colour.
    w = int(34 * k)
    d.line([P(215, 725), P(312, 628)], fill=leaf_c, width=w)
    rib = bezier((345, 597), (450, 495), (590, 360), (765, 172), 48)
    if not mono:
        d.line([P(*p) for p in rib], fill=vein_c, width=int(26 * k), joint='curve')
        ang = math.atan2(172 - 597, 765 - 345)
        for t0, ln in ((0.28, 150), (0.5, 135), (0.72, 100)):
            x, y = rib[int(t0 * 48)]
            for sgn in (1, -1):
                a = ang + sgn * math.radians(38)
                d.line([P(x, y), P(x + ln * math.cos(a), y + ln * math.sin(a))], fill=vein_c, width=int(16 * k))

    # Water drop at lower right.
    cx, cy, r = 700, 690, 95
    top = (cx, cy - 2.1 * r)
    right = bezier(top, (cx + 0.35 * r, cy - 1.4 * r), (cx + r, cy - 0.7 * r), (cx + r, cy), 32)
    left = [(2 * cx - x, y) for x, y in reversed(right)]
    d.pieslice([P(cx - r, cy - r), P(cx + r, cy + r)], 0, 180, fill=drop_c)
    d.polygon([P(*p) for p in left + right], fill=drop_c)

    # Two furrows (soil lines) under everything.
    for i, (y, x0, x1) in enumerate(((860, 150, 850), (940, 250, 750))):
        d.rounded_rectangle([P(x0, y - 18), P(x1, y + 18)], radius=int(18 * k), fill=soil_c)
    return im


def square(bg, scale, round_corners=False, mono=False):
    im = Image.new('RGBA', (S, S), bg + (255,) if bg else (0, 0, 0, 0))
    if round_corners:
        mask = Image.new('L', (S, S), 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * 0.22), fill=255)
        im.putalpha(mask)
    m = motif(scale, mono)
    im.alpha_composite(m)
    return im


def save(im, path, size, rgb=False):
    path = ROOT / path
    path.parent.mkdir(parents=True, exist_ok=True)
    out = im.resize((size, size), Image.LANCZOS)
    if rgb:
        bg = Image.new('RGB', out.size, PAPER)
        bg.paste(out, mask=out.split()[3])
        out = bg
    out.save(path, optimize=True)


def feature_graphic():
    """1024 x 500 banner: the motif on the left, the name and what it does on the right."""
    w, h, k = 1024, 500, 2  # drawn at 2x, then scaled down
    im = Image.new('RGB', (w * k, h * k), PAPER)
    d = ImageDraw.Draw(im)
    m = motif(0.9).resize((400 * k, 400 * k), Image.LANCZOS)
    im.paste(m, (40 * k, 50 * k), m)
    fonts = ROOT / 'flutter_app/assets/fonts'
    x, room = 470 * k, (1024 - 470 - 50) * k
    size = 86
    while ImageFont.truetype(str(fonts / 'RedHatDisplay-SemiBold.ttf'), size * k).getlength('Smart Farming') > room:
        size -= 2
    title = ImageFont.truetype(str(fonts / 'RedHatDisplay-SemiBold.ttf'), size * k)
    body = ImageFont.truetype(str(fonts / 'RedHatText-Medium.ttf'), 32 * k)
    d.text((x, 150 * k), 'Smart Farming', font=title, fill=INK)
    d.rectangle([x, 262 * k, x + 120 * k, 270 * k], fill=ACCENT)
    for i, line in enumerate(('Soil moisture and automatic', 'irrigation, leaf disease check')):
        d.text((x, (296 + i * 46) * k), line, font=body, fill=(88, 81, 76))
    out = ROOT / 'play-store/art/feature-graphic.png'
    im.resize((w, h), Image.LANCZOS).save(out, optimize=True)


def main():
    full = square(PAPER, 0.78)
    rounded = square(PAPER, 0.74, round_corners=True)
    fg = square(None, 0.56)          # adaptive: 108 dp canvas, motif inside the 66 dp safe zone
    mono = square(None, 0.56, mono=True)
    res = 'flutter_app/android/app/src/main/res'
    for name, px in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):
        save(rounded, f'{res}/mipmap-{name}/ic_launcher.png', px)
        save(fg, f'{res}/mipmap-{name}/ic_launcher_foreground.png', px * 108 // 48)
        save(mono, f'{res}/mipmap-{name}/ic_launcher_monochrome.png', px * 108 // 48)
    save(full, 'flutter_app/web/icons/Icon-512.png', 512, rgb=True)
    save(full, 'flutter_app/web/icons/Icon-192.png', 192, rgb=True)
    maskable = square(PAPER, 0.62)
    save(maskable, 'flutter_app/web/icons/Icon-maskable-512.png', 512, rgb=True)
    save(maskable, 'flutter_app/web/icons/Icon-maskable-192.png', 192, rgb=True)
    save(full, 'flutter_app/web/favicon.png', 32, rgb=True)
    save(full, 'play-store/art/icon-512.png', 512, rgb=True)
    feature_graphic()


if __name__ == '__main__':
    main()
