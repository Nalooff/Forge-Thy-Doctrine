#!/usr/bin/env python3
"""Developer tool: bakes the HUD chrome (iron plate, recessed screen, tabs, gauge cells, round frame) into PNGs.

    python3 tools/make_hud_textures.py          (needs Pillow: pip install pillow)

The PNGs land in assets/ui/hud/ and are used as 9-slice StyleBoxTexture frames by the theme
(tools/bake_themes.gd, types ConsolePlate / ConsoleScreen / ConsoleTab / SegFill / SegBack), so the panels are plain
containers in the scene editor and scale with their content. Colours are the same as scripts/arena/hud.gd.
Everything is drawn at 4x and shrunk, so the edges are smooth; the 9-slice margins are listed next to each file and
must match the StyleBoxTexture margins in bake_themes.gd.
"""
import math
import os
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "ui", "hud")
SS = 4  # supersampling

IRON = (19, 17, 17)
SCREEN = (8, 4, 3)
BLACK = (0, 0, 0)
ORANGE = (242, 107, 20)
ORANGE_DIM = (153, 69, 18)
EMBER = (255, 209, 115)
AMBER = (255, 168, 56)
RED = (230, 31, 20)
BLUE = (89, 166, 255)
RIVET = (107, 92, 82)
DARK_TAB = (28, 15, 11)


def canvas(w, h):
    return Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))


def finish(img, w, h, name):
    img = img.resize((w, h), Image.LANCZOS)
    os.makedirs(OUT, exist_ok=True)
    img.save(os.path.join(OUT, name))
    print("wrote", name, w, "x", h)


def S(v):
    return v * SS


def poly(d, pts, fill=None, outline=None, width=1.0):
    p = [(S(x), S(y)) for x, y in pts]
    if fill is not None:
        d.polygon(p, fill=fill)
    if outline is not None:
        d.line(p + [p[0]], fill=outline, width=int(S(width)), joint="curve")


def chamfer(w, h, c, o=0.0):
    return [(c + o, o), (w - c - o, o), (w - o, c + o), (w - o, h - c - o), (w - c - o, h - o), (c + o, h - o), (o, h - c - o), (o, c + o)]


def circle(d, cx, cy, r, fill):
    d.ellipse([S(cx - r), S(cy - r), S(cx + r), S(cy + r)], fill=fill)


# ---------------------------------------------------------------- console plate
# margins: left 14, top 31, right 14, bottom 18; the 28 px middle column repeats (rivets on top, hazard stripe at the bottom)
def plate():
    ml, mt, mr, mb, mid, mc = 14, 31, 14, 18, 28, 8
    w, h = ml + mid + mr, mt + mc + mb
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    frame = chamfer(w, h, 10)
    poly(d, frame, fill=IRON + (255,))
    poly(d, frame, outline=BLACK + (255,), width=3)
    trim = chamfer(w, h, 7, 4)
    poly(d, trim, outline=BLACK + (255,), width=3)
    poly(d, trim, outline=ORANGE_DIM + (255,), width=1.5)
    # rivet: one per 28 px tile, in the middle of the column
    cx = ml + mid / 2
    circle(d, cx, 4.5, 2.0, BLACK + (255,))
    circle(d, cx, 4.5, 1.3, RIVET + (255,))
    # hazard stripe: period 14, parallelograms 7 wide; drawn into the middle column only, wrapping around so it tiles
    strip = Image.new("RGBA", (mid * SS, h * SS), (0, 0, 0, 0))
    sd = ImageDraw.Draw(strip)
    hy = h - 12
    for k in range(5):
        hx = k * 7 - 7
        for shift in (0, mid):
            col = ORANGE + (255,) if k % 2 == 0 else (10, 8, 8, 255)
            pts = [(hx + shift, hy + 5), (hx + 4 + shift, hy), (hx + 11 + shift, hy), (hx + 7 + shift, hy + 5)]
            sd.polygon([(S(x - 0), S(y)) for x, y in pts], fill=col)
            sd.polygon([(S(x - mid), S(y)) for x, y in pts], fill=col)
    img.alpha_composite(strip, (S(ml), 0))
    finish(img, w, h, "console_plate.png")


# ---------------------------------------------------------------- recessed screen
# margins: 10 on every side; the 4 x 3 centre repeats (a scan line every 3 px)
def screen():
    m, cw, ch = 10, 4, 3
    w, h = m * 2 + cw, m * 2 + ch
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, S(w) - 1, S(h) - 1], fill=BLACK + (255,))
    d.rectangle([S(2), S(2), S(w - 2) - 1, S(h - 2) - 1], fill=SCREEN + (255,))
    d.rectangle([S(2), S(2), S(w - 2) - 1, S(h - 2) - 1], outline=ORANGE_DIM + (255,), width=S(1))
    # scan line on the first pixel row of every 3 px, across the inner area
    line = tuple(int(SCREEN[i] + (c - SCREEN[i]) * 0.07) for i, c in enumerate((255, 102, 26))) + (255,)
    y = m
    d.rectangle([S(3), S(y), S(w - 3) - 1, S(y + 1) - 1], fill=line)
    # amber corner brackets
    for cx, cy, sx, sy in ((2, 2, 1, 1), (w - 2, 2, -1, 1), (2, h - 2, 1, -1), (w - 2, h - 2, -1, -1)):
        d.line([(S(cx), S(cy)), (S(cx + 9 * sx), S(cy))], fill=AMBER + (255,), width=int(S(1.5)))
        d.line([(S(cx), S(cy)), (S(cx), S(cy + 9 * sy))], fill=AMBER + (255,), width=int(S(1.5)))
    finish(img, w, h, "console_screen.png")


# ---------------------------------------------------------------- tabs
# margins: left 7, right 7, top 2, bottom 2
def tab(name, active, hover=False):
    w, h = 20, 25
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    pts = [(0, h), (4, 0), (w - 4, 0), (w, h)]
    fill = ORANGE if active else ((48, 22, 12) if hover else DARK_TAB)
    poly(d, pts, fill=fill + (255,))
    poly(d, pts, outline=BLACK + (255,), width=2.5)
    poly(d, [(1.2, h), (4.6, 1.0), (w - 4.6, 1.0), (w - 1.2, h)], outline=(EMBER if active else ORANGE_DIM) + (255,), width=1.0)
    finish(img, w, h, name)


# ---------------------------------------------------------------- gauge cells (17 x 9, one cell per tile)
def cells(name, lit):
    w, h = 17, 9
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, S(w) - 1, S(h) - 1], fill=(13, 6, 5, 255))
    cell = (255, 255, 255, 255) if lit else (36, 18, 13, 255)
    d.rectangle([S(2), S(1), S(w - 2) - 1, S(h - 1.5) - 1], fill=cell)
    finish(img, w, h, name)


# ---------------------------------------------------------------- title bar decoration (grill + two lamps)
def title_deco():
    w, h = 62, 16
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    for v in range(4):
        d.rectangle([S(v * 6), S(3), S(v * 6 + 3) - 1, S(13) - 1], fill=BLACK + (255,))
    for cx, col in ((34, BLUE), (44, RED)):
        circle(d, cx, 8, 3.2, BLACK + (255,))
        circle(d, cx, 8, 2.2, col + (255,))
    finish(img, w, h, "console_deco.png")


# ---------------------------------------------------------------- round frame (radar, log), drawn for a 312 px panel at 2x
def round_frame():
    ref = 312
    size = ref * 2
    img = Image.new("RGBA", (size * SS, size * SS), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    k = 2 * SS  # reference px -> canvas px
    c = ref / 2
    R = ref / 2 - 2
    sr = ref / 2 - 18

    def e(cx, cy, r, fill=None, outline=None, width=1.0):
        box = [(cx - r) * k, (cy - r) * k, (cx + r) * k, (cy + r) * k]
        if fill is not None:
            d.ellipse(box, fill=fill)
        if outline is not None:
            d.ellipse(box, outline=outline, width=max(1, int(width * k)))

    e(c, c, R + 1.5, fill=BLACK + (255,))
    e(c, c, R, fill=IRON + (255,))
    e(c, c, R - 3.0, outline=BLACK + (255,), width=3.0)
    e(c, c, R - 3.0, outline=ORANGE_DIM + (255,), width=1.5)
    for i in range(72):
        a = i * math.tau / 72
        l = 8.0 if i % 6 == 0 else 4.0
        r0, r1 = R - 15 - l, R - 15
        d.line([((c + math.cos(a) * r0) * k, (c + math.sin(a) * r0) * k), ((c + math.cos(a) * r1) * k, (c + math.sin(a) * r1) * k)],
               fill=(ORANGE if i % 6 == 0 else ORANGE_DIM) + (255,), width=int(1.2 * k))
    for i in range(8):
        a = i * math.tau / 8 + math.pi / 8
        bx, by = c + math.cos(a) * (R - 7), c + math.sin(a) * (R - 7)
        e(bx, by, 3.2, fill=BLACK + (255,))
        e(bx, by, 2.0, fill=RIVET + (255,))
    e(c, c, sr + 1.5, fill=BLACK + (255,))
    e(c, c, sr, fill=SCREEN + (255,))
    e(c, c, sr, outline=ORANGE_DIM + (255,), width=1.2)
    for start in (-0.9, math.pi - 0.9):
        box = [(c - (sr - 4)) * k, (c - (sr - 4)) * k, (c + (sr - 4)) * k, (c + (sr - 4)) * k]
        d.arc(box, math.degrees(start), math.degrees(start + 1.8), fill=(230, 51, 26, 140), width=int(1.2 * k))
    e(c - 14, c + R - 9, 2.5, fill=BLUE + (255,))
    e(c + 14, c + R - 9, 2.5, fill=RED + (255,))
    finish(img, size, size, "round_frame.png")


if __name__ == "__main__":
    plate()
    screen()
    tab("tab_normal.png", False)
    tab("tab_hover.png", False, True)
    tab("tab_active.png", True)
    cells("seg_dim.png", False)
    cells("seg_lit.png", True)
    title_deco()
    round_frame()
