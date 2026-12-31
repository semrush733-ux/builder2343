#!/usr/bin/env python3
"""Draws the Hot Lite Player launcher icons, splash logo and Android TV banner into android_overlay/."""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

FONT = sys.argv[1] if len(sys.argv) > 1 else '/usr/share/fonts/truetype/google-fonts/Poppins-Bold.ttf'
RES = 'android_overlay/app/src/main/res'
BG = (12, 6, 4)
FIRE = [(255, 200, 61), (255, 122, 26), (255, 59, 31)]  # low (yellow), mid (orange), top (red)
# Same curves as kFlame in lib/theme.dart (start 0.5, 0.98).
FLAME = [
    (0.22, 0.98, 0.08, 0.76, 0.20, 0.52),
    (0.28, 0.38, 0.46, 0.30, 0.44, 0.03),
    (0.62, 0.14, 0.68, 0.30, 0.62, 0.44),
    (0.70, 0.40, 0.76, 0.34, 0.78, 0.26),
    (0.97, 0.50, 0.92, 0.84, 0.70, 0.94),
    (0.64, 0.97, 0.57, 0.98, 0.50, 0.98),
]


def flame_poly(x0, y0, w, h, n=40):
    pts = []
    px, py = 0.5, 0.98
    for (a, b, c, d, e, f) in FLAME:
        for i in range(1, n + 1):
            t = i / n
            u = 1 - t
            x = u**3 * px + 3 * u * u * t * a + 3 * u * t * t * c + t**3 * e
            y = u**3 * py + 3 * u * u * t * b + 3 * u * t * t * d + t**3 * f
            pts.append((x0 + x * w, y0 + y * h))
        px, py = e, f
    return pts


def gradient(w, h):
    """Vertical fire gradient: yellow at the bottom, orange, red at the tip."""
    y = np.linspace(1, 0, h)[:, None] * np.ones((1, w))  # 1 at the top
    out = np.zeros((h, w, 3), dtype=np.float32)
    for c in range(3):
        lo, mid, top = FIRE[0][c], FIRE[1][c], FIRE[2][c]
        out[..., c] = np.where(y < 0.5, lo + (mid - lo) * (y / 0.5), mid + (top - mid) * ((y - 0.5) / 0.5))
    return Image.fromarray(out.astype(np.uint8), 'RGB')


def mark(size, scale=1.0, bg=None, mono=False):
    """The flame with a play triangle cut out, in a square canvas; scale shrinks it (adaptive-icon safe zone)."""
    k = 4
    S = size * k
    mask = Image.new('L', (S, S), 0)
    d = ImageDraw.Draw(mask)
    side = S * 0.94 * scale
    x0 = (S - side) / 2
    y0 = (S - side) / 2
    d.polygon(flame_poly(x0, y0, side, side), fill=255)
    core = Image.new('L', (S, S), 0)
    ImageDraw.Draw(core).polygon(flame_poly(x0 + side * 0.27, y0 + side * 0.46, side * 0.46, side * 0.52), fill=255)
    d.polygon([(x0 + side * 0.41, y0 + side * 0.52), (x0 + side * 0.65, y0 + side * 0.67), (x0 + side * 0.41, y0 + side * 0.82)], fill=0)
    base = Image.new('RGBA', (S, S), (0, 0, 0, 0) if bg is None else bg + (255,))
    if mono:
        base.paste(Image.new('RGB', (S, S), (255, 255, 255)), (0, 0), mask)
    else:
        base.paste(gradient(S, S), (0, 0), mask)
        core = Image.composite(core.point(lambda v: int(v * 0.33)), Image.new('L', (S, S), 0), mask)
        base.paste(Image.new('RGB', (S, S), (255, 243, 196)), (0, 0), core)
    return base.resize((size, size), Image.LANCZOS)


def rounded_bg(size, radius_frac=0.22):
    k = 4
    S = size * k
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, S - 1, S - 1), radius=int(S * radius_frac), fill=BG + (255,))
    return img.resize((size, size), Image.LANCZOS)


def legacy_icon(size, round_=False):
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    if round_:
        k = 4
        m = Image.new('L', (size * k, size * k), 0)
        ImageDraw.Draw(m).ellipse((0, 0, size * k - 1, size * k - 1), fill=255)
        m = m.resize((size, size), Image.LANCZOS)
        img.paste(Image.new('RGBA', (size, size), BG + (255,)), (0, 0), m)
    else:
        img = rounded_bg(size)
    img.alpha_composite(mark(size, 0.74))
    return img


def banner(w, h):
    k = 2
    img = Image.new('RGB', (w * k, h * k), BG)
    # soft colour glows
    glow = Image.new('RGB', (w * k, h * k), BG)
    gd = ImageDraw.Draw(glow)
    gd.ellipse((-w * 0.2 * k, -h * 0.5 * k, w * 0.5 * k, h * 0.8 * k), fill=(120, 40, 8))
    gd.ellipse((w * 0.55 * k, h * 0.4 * k, w * 1.2 * k, h * 1.4 * k), fill=(90, 18, 8))
    from PIL import ImageFilter
    glow = glow.filter(ImageFilter.GaussianBlur(h * 0.35 * k))
    img = Image.blend(img, glow, 0.9)
    m = mark(int(h * 0.52 * k), 1.0)
    img_rgba = img.convert('RGBA')
    mx = int(w * 0.09 * k)
    my = int((h * k - m.size[1]) / 2)
    img_rgba.alpha_composite(m, (mx, my))
    # wordmark
    d = ImageDraw.Draw(img_rgba)
    f1 = ImageFont.truetype(FONT, int(h * 0.30 * k))
    f2 = ImageFont.truetype(FONT, int(h * 0.085 * k))
    tx = mx + m.size[0] + int(w * 0.035 * k)
    word = Image.new('L', (w * k, h * k), 0)
    ImageDraw.Draw(word).text((tx, int(h * 0.27 * k)), 'HOT', font=f1, fill=255)
    img_rgba.paste(gradient(w * k, h * k), (0, 0), word)
    # letter-spaced subtitle
    sx = tx + int(h * 0.01 * k)
    sy = int(h * 0.62 * k)
    for ch in 'LITE PLAYER':
        d.text((sx, sy), ch, font=f2, fill=(217, 165, 138))
        sx += d.textlength(ch, font=f2) + int(h * 0.022 * k)
    return img_rgba.convert('RGB').resize((w, h), Image.LANCZOS)


DENS = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0}
for name, f in DENS.items():
    d = f'{RES}/mipmap-{name}'
    os.makedirs(d, exist_ok=True)
    legacy_icon(int(48 * f)).save(f'{d}/ic_launcher.png')
    legacy_icon(int(48 * f), True).save(f'{d}/ic_launcher_round.png')
    fg = int(108 * f)
    mark(fg, 0.56).save(f'{d}/ic_launcher_foreground.png')
    mark(fg, 0.56, mono=True).save(f'{d}/ic_launcher_monochrome.png')
    sd = f'{RES}/drawable-{name}'
    os.makedirs(sd, exist_ok=True)
    mark(int(96 * f), 1.0).save(f'{sd}/splash_logo.png')
    banner(int(320 * f), int(180 * f)).save(f'{sd}/tv_banner.png')

with open(f'{RES}/values/ic_launcher_background.xml', 'w') as fh:
    fh.write('''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#06070F</color>
    <color name="splash_background">#06070F</color>
</resources>
''')
print('icons written')
