#!/usr/bin/env python3
"""Store pictures for Google Play: app icon 512, feature graphic 1024x500 and a TV banner."""
import os, sys
from PIL import Image, ImageDraw, ImageFont
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
sym = Image.open('assets/symbol.png').convert('RGBA')
logo = Image.open('assets/logo.png').convert('RGBA')
def bg(w, h):
    im = Image.new('RGB', (w, h), (12, 14, 24)); d = ImageDraw.Draw(im)
    for y in range(h):
        t = y / h; d.line([(0, y), (w, y)], fill=(int(14 + 30 * t), int(16 + 22 * t), int(30 + 40 * t)))
    return im
def paste_fit(im, src, box):
    s = src.copy(); s.thumbnail((box[2] - box[0], box[3] - box[1]), Image.LANCZOS)
    im.paste(s, (box[0] + (box[2] - box[0] - s.width) // 2, box[1] + (box[3] - box[1] - s.height) // 2), s)
icon = bg(512, 512); paste_fit(icon, sym, (96, 96, 416, 416)); icon.save(f'{out}/app-icon-512.png')
fg = bg(1024, 500); paste_fit(fg, logo, (212, 150, 812, 350)); fg.save(f'{out}/feature-graphic-1024x500.png')
tv = bg(1280, 720); paste_fit(tv, logo, (320, 230, 960, 490)); tv.save(f'{out}/android-tv-banner-1280x720.png')
