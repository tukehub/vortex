#!/usr/bin/env python3
"""The Painted Mosque's façade panels: godot/assets/textures/painted_panels.png.

An original drawing in the manner of Tetovë's Xhamia e Larme: four portrait
panels side by side (each 256 x 512 px, one bay of wall about 1.6 x 3.2 m),
each in a red-and-ochre frame on a warm cream ground:
  0  a vase of flowers under a pointed arch
  1  a cypress between two tulips
  2  a rosette medallion with corner fans
  3  a lattice of lozenges with small flowers
TetoveHeritage maps one panel per bay (u = panel / 4). Nothing is copied
from photographs; the motifs are generic Ottoman-Balkan painted decoration.

    python3 tools/build_painted_panels.py
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[1] / 'godot' / 'assets' / 'textures' / 'painted_panels.png'
W, H = 256, 512
CREAM = (238, 226, 196)
CREAM_DARK = (222, 205, 168)
RED = (168, 52, 40)
OCHRE = (196, 140, 52)
GREEN = (58, 104, 66)
LEAF = (88, 134, 70)
BLUE = (52, 86, 132)
ROSE = (196, 92, 92)
BROWN = (92, 58, 36)


def frame(d, x0):
    d.rectangle([x0, 0, x0 + W - 1, H - 1], fill=RED)
    d.rectangle([x0 + 8, 8, x0 + W - 9, H - 9], fill=OCHRE)
    d.rectangle([x0 + 14, 14, x0 + W - 15, H - 15], fill=CREAM)
    # A thin inner line and little corner stars.
    d.rectangle([x0 + 22, 22, x0 + W - 23, H - 23], outline=RED, width=2)
    for cx, cy in [(x0 + 22, 22), (x0 + W - 23, 22), (x0 + 22, H - 23), (x0 + W - 23, H - 23)]:
        d.ellipse([cx - 5, cy - 5, cx + 5, cy + 5], fill=BLUE)


def flower(d, cx, cy, r, petal, centre=OCHRE, n=6):
    for k in range(n):
        a = 2 * math.pi * k / n
        px, py = cx + math.cos(a) * r, cy + math.sin(a) * r
        d.ellipse([px - r * 0.62, py - r * 0.62, px + r * 0.62, py + r * 0.62], fill=petal)
    d.ellipse([cx - r * 0.55, cy - r * 0.55, cx + r * 0.55, cy + r * 0.55], fill=centre)


def leaf(d, x, y, length, angle, col=LEAF):
    a = math.radians(angle)
    tip = (x + math.cos(a) * length, y + math.sin(a) * length)
    side = (math.cos(a + math.pi / 2) * length * 0.28, math.sin(a + math.pi / 2) * length * 0.28)
    mid = (x + math.cos(a) * length * 0.5, y + math.sin(a) * length * 0.5)
    d.polygon([(x, y), (mid[0] + side[0], mid[1] + side[1]), tip, (mid[0] - side[0], mid[1] - side[1])], fill=col)


def tulip(d, cx, base, h, col=RED):
    d.line([cx, base, cx, base - h], fill=GREEN, width=4)
    leaf(d, cx, base - h * 0.35, h * 0.45, -130)
    leaf(d, cx, base - h * 0.45, h * 0.45, -50)
    top = base - h
    d.polygon([(cx - 14, top + 10), (cx - 16, top - 14), (cx - 6, top - 4), (cx, top - 20), (cx + 6, top - 4),
               (cx + 16, top - 14), (cx + 14, top + 10)], fill=col)


def panel_vase(d, x0):
    cx = x0 + W // 2
    # Pointed arch niche.
    d.rectangle([x0 + 40, 150, x0 + W - 41, H - 50], fill=CREAM_DARK)
    d.pieslice([x0 + 40, 60, x0 + W - 41, 240], 180, 360, fill=CREAM_DARK)
    d.line([x0 + 40, 150, x0 + 40, H - 50], fill=RED, width=3)
    d.line([x0 + W - 41, 150, x0 + W - 41, H - 50], fill=RED, width=3)
    d.arc([x0 + 40, 60, x0 + W - 41, 240], 180, 360, fill=RED, width=3)
    # The vase.
    d.ellipse([cx - 42, 330, cx + 42, 420], fill=BLUE)
    d.rectangle([cx - 18, 300, cx + 18, 345], fill=BLUE)
    d.rectangle([cx - 26, 296, cx + 26, 306], fill=OCHRE)
    d.rectangle([cx - 30, 410, cx + 30, 424], fill=OCHRE)
    for k in range(3):
        d.arc([cx - 36, 344 + k * 18, cx + 36, 372 + k * 18], 0, 180, fill=CREAM, width=2)
    # Stems and flowers.
    for dx, top, col in [(-52, 170, RED), (0, 130, ROSE), (52, 170, RED), (-28, 220, OCHRE), (28, 220, OCHRE)]:
        d.line([cx, 300, cx + dx, top + 20], fill=GREEN, width=4)
        leaf(d, cx + dx * 0.5, (300 + top) * 0.5 + 10, 26, -150 if dx < 0 else -30)
        flower(d, cx + dx, top, 13, col)


def panel_cypress(d, x0):
    cx = x0 + W // 2
    d.polygon([(cx, 70), (cx + 40, 250), (cx + 46, 380), (cx + 30, 430), (cx - 30, 430), (cx - 46, 380), (cx - 40, 250)], fill=GREEN)
    for k in range(9):
        y = 110 + k * 36
        half = 12 + k * 4.0
        d.arc([cx - half, y - 10, cx + half, y + 14], 20, 160, fill=LEAF, width=3)
    d.rectangle([cx - 7, 430, cx + 7, 462], fill=BROWN)
    d.rectangle([cx - 46, 462, cx + 46, 476], fill=RED)
    tulip(d, x0 + 54, 462, 120, RED)
    tulip(d, x0 + W - 54, 462, 120, ROSE)
    flower(d, x0 + 54, 80, 12, BLUE, OCHRE, 5)
    flower(d, x0 + W - 54, 80, 12, BLUE, OCHRE, 5)


def panel_rosette(d, x0):
    cx, cy = x0 + W // 2, H // 2
    d.ellipse([cx - 92, cy - 92, cx + 92, cy + 92], fill=RED)
    d.ellipse([cx - 84, cy - 84, cx + 84, cy + 84], fill=CREAM_DARK)
    for k in range(12):
        a = 2 * math.pi * k / 12
        px, py = cx + math.cos(a) * 58, cy + math.sin(a) * 58
        d.ellipse([px - 20, py - 20, px + 20, py + 20], fill=BLUE if k % 2 else GREEN)
    flower(d, cx, cy, 28, RED, OCHRE, 8)
    # Corner fans and a garland above and below.
    for fx, fy, start in [(x0 + 22, 22, 0), (x0 + W - 23, 22, 90), (x0 + W - 23, H - 23, 180), (x0 + 22, H - 23, 270)]:
        d.pieslice([fx - 60, fy - 60, fx + 60, fy + 60], start, start + 90, fill=OCHRE)
        d.pieslice([fx - 40, fy - 40, fx + 40, fy + 40], start, start + 90, fill=RED)
    for y in (96, H - 96):
        for k in range(6):
            x = x0 + 46 + k * 33
            d.arc([x - 16, y - 12, x + 16, y + 12], 0, 180, fill=GREEN, width=4)
            d.ellipse([x - 5, y - 5, x + 5, y + 5], fill=ROSE)


def panel_lattice(d, x0):
    step_x, step_y = 54, 70
    for j in range(-1, 16):
        for i in range(-1, 6):
            cx = x0 + 22 + i * step_x + (step_x // 2 if j % 2 else 0)
            cy = 22 + j * step_y // 2 + 20
            pts = [(cx, cy - step_y // 2), (cx + step_x // 2, cy), (cx, cy + step_y // 2), (cx - step_x // 2, cy)]
            d.polygon(pts, outline=RED)
            d.line(pts + [pts[0]], fill=RED, width=3)
            flower(d, cx, cy, 7, BLUE if (i + j) % 2 else ROSE, OCHRE, 5)


def main():
    img = Image.new('RGB', (W * 4, H), CREAM)
    d = ImageDraw.Draw(img)
    for k, draw in enumerate([panel_vase, panel_cypress, panel_rosette, panel_lattice]):
        x0 = k * W
        frame(d, x0)
        # Lattice is clipped to its frame: draw on its own canvas.
        if draw is panel_lattice:
            tile = Image.new('RGB', (W, H), CREAM)
            td = ImageDraw.Draw(tile)
            panel_lattice(td, 0)
            img.paste(tile.crop((24, 24, W - 24, H - 24)), (x0 + 24, 24))
        else:
            draw(d, x0)
    # A little softness and age: blur a touch, then a faint stain overlay.
    img = img.filter(ImageFilter.GaussianBlur(0.6))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT, optimize=True)
    print(OUT, img.size)


if __name__ == '__main__':
    main()
