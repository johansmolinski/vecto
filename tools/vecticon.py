#!/usr/bin/env python3
"""Vecto's icon: a cart carrying files (a page and a disk), on its way.

usage: tools/vecticon.py gfx/icon-mwb.png   (also gfx/icon-mwb-x8.png, a
preview; not kept)
"""
import sys
from PIL import Image

MWB = [(149, 149, 149), (0, 0, 0), (255, 255, 255), (59, 103, 162),
       (123, 123, 123), (175, 175, 175), (170, 144, 124), (255, 169, 151)]
BG, K, W, B, D, L, T, P = range(8)
WD, HT = 48, 41
px = [[BG] * WD for _ in range(HT)]


def put(x, y, c):
    if 0 <= x < WD and 0 <= y < HT:
        px[y][x] = c


def rect(x0, y0, x1, y1, c):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            put(x, y, c)


def hline(x0, x1, y, c):
    rect(x0, y, x1, y, c)


def vline(x, y0, y1, c):
    rect(x, y0, x, y1, c)


def line(x0, y0, x1, y1, c):
    dx, dy = abs(x1 - x0), -abs(y1 - y0)
    sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
    e = dx + dy
    while True:
        put(x0, y0, c)
        if (x0, y0) == (x1, y1):
            break
        e2 = 2 * e
        if e2 >= dy:
            e += dy
            x0 += sx
        if e2 <= dx:
            e += dx
            y0 += sy


def disc(cx, cy, r, c):
    for y in range(-r, r + 1):
        for x in range(-r, r + 1):
            if x * x + y * y <= r * r + r * 0.8:
                put(cx + x, cy + y, c)


# --- speed lines, behind the cart (it goes to the right) ---
for y, x0, x1 in ((15, 0, 7), (21, 2, 8), (27, 0, 6)):
    hline(x0, x1, y, W)
    hline(x0 + 1, x1 + 1, y + 1, D)

# --- the page, at the back of the load ---
PX0, PY0, PX1, PY1 = 11, 1, 29, 25
rect(PX0, PY0, PX1, PY1, K)
rect(PX0 + 1, PY0 + 1, PX1 - 1, PY1 - 1, W)
# shade along the right and bottom edges
vline(PX1 - 1, PY0 + 7, PY1 - 1, L)
hline(PX0 + 1, PX1 - 1, PY1 - 1, L)
# folded corner, top right
F = 6
for i in range(F + 1):
    for j in range(F + 1 - i):
        put(PX1 - j, PY0 + i, BG)
for i in range(F):
    put(PX1 - F + i, PY0 + i, K)      # the fold's diagonal
    for j in range(i + 1):
        put(PX1 - F + j, PY0 + i + 1, L)
vline(PX1 - F, PY0, PY0 + F, K)
hline(PX1 - F, PX1, PY0 + F, K)
for i in range(1, F):
    put(PX1 - F + i, PY0 + i, K)
rect(PX1 - F + 1, PY0 + F - 1, PX1 - F + 1, PY0 + F - 1, L)
# text lines
for n, y in enumerate(range(PY0 + 4, PY1 - 3, 3)):
    x1 = PX1 - 3 if y > PY0 + F + 1 else PX1 - F - 2
    if n % 3 == 2:
        x1 -= 5
    hline(PX0 + 3, x1, y, B)

# --- the disk, in front of the page ---
DX0, DY0, DX1, DY1 = 23, 9, 40, 25
rect(DX0, DY0, DX1, DY1, K)
rect(DX0 + 1, DY0 + 1, DX1 - 1, DY1 - 1, B)
put(DX1 - 1, DY0 + 1, K)               # the cut corner
put(DX1, DY0, BG)
put(DX1, DY0 + 1, K)
put(DX1 - 1, DY0, BG)
# highlight top and left, shade right and bottom
hline(DX0 + 1, DX1 - 3, DY0 + 1, L)
vline(DX0 + 1, DY0 + 1, DY1 - 2, L)
# shutter, metal, at the top
rect(DX0 + 4, DY0, DX0 + 13, DY0 + 6, K)
rect(DX0 + 5, DY0 + 1, DX0 + 12, DY0 + 5, L)
hline(DX0 + 5, DX0 + 12, DY0 + 1, W)
rect(DX0 + 10, DY0 + 2, DX0 + 11, DY0 + 4, D)
# label, at the bottom
rect(DX0 + 3, DY0 + 9, DX1 - 3, DY1, K)
rect(DX0 + 4, DY0 + 10, DX1 - 4, DY1 - 1, W)
hline(DX0 + 6, DX1 - 7, DY0 + 12, D)
hline(DX0 + 6, DX1 - 9, DY0 + 14, D)

# --- the cart's bed: wooden boards ---
CX0, CY0, CX1, CY1 = 7, 25, 42, 32
rect(CX0, CY0, CX1, CY1, K)
rect(CX0 + 1, CY0 + 1, CX1 - 1, CY1 - 1, T)
hline(CX0 + 1, CX1 - 1, CY0 + 1, W)          # the light on top
hline(CX0 + 1, CX1 - 1, CY0 + 4, D)          # the seam between boards
hline(CX0 + 1, CX1 - 1, CY1 - 1, D)          # the shade below
for x in (CX0 + 1, CX0 + 2, CX1 - 2, CX1 - 1):  # the end posts
    vline(x, CY0 + 2, CY1 - 2, D if x > CX0 + 2 else T)
for x in (CX0 + 3, CX1 - 3):
    vline(x, CY0 + 1, CY1 - 1, K)
for x in range(CX0 + 6, CX1 - 4, 7):          # nails
    put(x, CY0 + 2, L)
    put(x, CY0 + 6, L)

# --- the shaft, forward, to be pulled by ---
line(CX1, CY0 + 3, 47, CY0 - 3, K)
line(CX1, CY0 + 4, 47, CY0 - 2, T)
line(CX1, CY0 + 5, 47, CY0 - 1, K)
put(47, CY0 - 3, K)

# --- wheels ---
for cx in (15, 34):
    cy, r = 34, 6
    disc(cx, cy, r, K)
    disc(cx, cy, r - 1, D)
    disc(cx, cy, r - 2, L)
    # spokes
    hline(cx - r + 2, cx + r - 2, cy, D)
    vline(cx, cy - r + 2, cy + r - 2, D)
    for d in (-2, 2):
        put(cx + d, cy + d, D)
        put(cx + d, cy - d, D)
    # hub
    rect(cx - 1, cy - 1, cx + 1, cy + 1, K)
    put(cx, cy, B)
    # the light on the tyre, top left
    for x, y in ((-3, -4), (-4, -3), (-2, -5), (-5, -2)):
        put(cx + x, cy + y, W)

# --- MagicWB shading: dithered, the light from the top left ---
def shade(x0, y0, x1, y1, frm, to, phase=0):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            if 0 <= x < WD and 0 <= y < HT and px[y][x] == frm \
                    and (x + y + phase) % 2 == 0:
                px[y][x] = to


shade(DX1 - 2, DY0 + 2, DX1 - 1, DY1 - 1, B, K)       # the disk's right side
shade(DX0 + 1, DY1 - 1, DX0 + 2, DY1 - 1, B, K)       # ... and its bottom
shade(PX0 + 1, PY1 - 3, PX0 + 11, PY1 - 2, W, L)      # the page, near the bed
shade(CX0 + 4, CY1 - 2, CX1 - 4, CY1 - 2, T, D)       # the lower board

img = Image.new("P", (WD, HT))
pal = []
for c in MWB:
    pal += c
img.putpalette(pal)
img.putdata([c for row in px for c in row])
img.info["transparency"] = 0
out = sys.argv[1]
img.save(out, transparency=0)
prev = img.convert("RGB").resize((WD * 8, HT * 8), Image.NEAREST)
prev.save(out.replace(".png", "-x8.png"))
