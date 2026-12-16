"""Draws the Royal Net app icons (client: blue badge, admin: gold badge).

python3 tool/make_icons.py   (needs: pip install cairocffi)
Writes <app>/assets/icon.png, icon_foreground.png and splash.png.
"""
import math
import os
import cairocffi as cairo

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

NAVY = (0x0A / 255, 0x16 / 255, 0x40 / 255)
NIGHT = (0x04 / 255, 0x0A / 255, 0x22 / 255)


def hexc(h, a=1.0):
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)) + (a,)


def rrect(cr, x, y, w, h, r):
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def svg_arc(cr, x1, y1, x2, y2, r):
    """Upper arc between two points at the same height (SVG sweep 1)."""
    cx = (x1 + x2) / 2
    half = (x2 - x1) / 2
    cy = y1 + math.sqrt(max(r * r - half * half, 0))
    a1 = math.atan2(y1 - cy, x1 - cx)
    a2 = math.atan2(y2 - cy, x2 - cx)
    cr.move_to(x1, y1)
    cr.arc(cx, cy, r, a1, a2)


def badge(cr, admin):
    """Badge in a 48-unit grid with a 3D extrusion below it."""
    side_a = hexc('7C4A03') if admin else hexc('1E1B6B')
    side_b = hexc('D97706') if admin else hexc('2A2894')
    depth = 7
    for i in range(depth, 0, -1):
        f = i / depth
        c = tuple(side_a[k] * f + side_b[k] * (1 - f) for k in range(3))
        rrect(cr, 0, 2.6 * f + 0.2, 48, 48, 14)
        cr.set_source_rgb(*c)
        cr.fill()
    g = cairo.LinearGradient(0, 0, 48, 48)
    stops = [hexc('FDE68A'), hexc('FBBF24'), hexc('D97706')] if admin else [hexc('2563EB'), hexc('3730A3')]
    for i, s in enumerate(stops):
        g.add_color_stop_rgba(i / (len(stops) - 1), *s)
    rrect(cr, 0, 0, 48, 48, 14)
    cr.set_source(g)
    cr.fill_preserve()
    sheen = cairo.LinearGradient(0, 0, 48, 48)
    sheen.add_color_stop_rgba(0.0, 1, 1, 1, 0.0)
    sheen.add_color_stop_rgba(0.42, 1, 1, 1, 0.22)
    sheen.add_color_stop_rgba(0.75, 1, 1, 1, 0.0)
    cr.set_source(sheen)
    cr.fill()
    rrect(cr, 0.5, 0.5, 47, 47, 13.5)
    cr.set_source_rgba(1, 1, 1, 0.35)
    cr.set_line_width(1)
    cr.stroke()

    crown = [(15.5, 13.5), (19.1, 16.6), (24, 11), (28.9, 16.6), (32.5, 13.5), (30.8, 22.5), (17.2, 22.5)]

    def crown_path(dy=0.0):
        cr.move_to(crown[0][0], crown[0][1] + dy)
        for x, y in crown[1:]:
            cr.line_to(x, y + dy)
        cr.close_path()

    crown_path(1.1)
    cr.set_source_rgba(0, 0, 0, 0.28)
    cr.fill()
    crown_path()
    cg = cairo.LinearGradient(0, 11, 0, 22.5)
    if admin:
        cg.add_color_stop_rgba(0, *hexc('1B2A6B'))
        cg.add_color_stop_rgba(1, *hexc('0A1640'))
    else:
        cg.add_color_stop_rgba(0, *hexc('FDE68A'))
        cg.add_color_stop_rgba(0.5, *hexc('FBBF24'))
        cg.add_color_stop_rgba(1, *hexc('D97706'))
    cr.set_source(cg)
    cr.fill()
    tip = hexc('0A1640') if admin else hexc('FBBF24')
    for x, y in [(15.5, 13.5), (24, 11), (32.5, 13.5)]:
        cr.arc(x, y, 1.3, 0, 2 * math.pi)
        cr.set_source_rgba(*tip)
        cr.fill()

    sig = hexc('0A1640') if admin else (1, 1, 1, 1)
    cr.set_line_width(3.2)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    for dy, col in [(1.0, (0, 0, 0, 0.25)), (0.0, sig)]:
        svg_arc(cr, 13.5, 31 + dy, 34.5, 31 + dy, 14.5)
        cr.set_source_rgba(*col)
        cr.stroke()
        svg_arc(cr, 18.2, 35.2 + dy, 29.8, 35.2 + dy, 8)
        cr.set_source_rgba(*col)
        cr.stroke()
        cr.arc(24, 39.6 + dy, 2.3, 0, 2 * math.pi)
        cr.set_source_rgba(*col)
        cr.fill()


def draw(path, size, admin, background, scale):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    cr = cairo.Context(surf)
    if background:
        bg = cairo.RadialGradient(size * 0.3, size * 0.2, 0, size * 0.5, size * 0.5, size * 0.85)
        if admin:
            bg.add_color_stop_rgb(0, *hexc('1B2A6B')[:3])
            bg.add_color_stop_rgb(1, *NIGHT)
        else:
            bg.add_color_stop_rgb(0, *hexc('1A2C7A')[:3])
            bg.add_color_stop_rgb(1, *NIGHT)
        cr.rectangle(0, 0, size, size)
        cr.set_source(bg)
        cr.fill()
        # soft glow under the badge
        glow = cairo.RadialGradient(size / 2, size * 0.56, 0, size / 2, size * 0.56, size * 0.45)
        gcol = hexc('FBBF24') if admin else hexc('2563EB')
        glow.add_color_stop_rgba(0, gcol[0], gcol[1], gcol[2], 0.45)
        glow.add_color_stop_rgba(1, gcol[0], gcol[1], gcol[2], 0.0)
        cr.rectangle(0, 0, size, size)
        cr.set_source(glow)
        cr.fill()
    k = size * scale / 48
    cr.translate((size - 48 * k) / 2, (size - 50.6 * k) / 2)
    cr.scale(k, k)
    badge(cr, admin)
    surf.write_to_png(path)


for app, admin in (('client_app', False), ('admin_app', True)):
    out = os.path.join(ROOT, app, 'assets')
    os.makedirs(out, exist_ok=True)
    draw(os.path.join(out, 'icon.png'), 1024, admin, True, 0.64)
    draw(os.path.join(out, 'icon_foreground.png'), 1024, admin, False, 0.50)
    draw(os.path.join(out, 'splash.png'), 768, admin, False, 0.62)
    print('icons written for', app)
