#!/usr/bin/env python3
"""NEWBORN's yellow paint, covered in signatures: godot/assets/textures/newborn_signatures.png.

Prishtina's NEWBORN letters (2008) were signed by thousands of people on the
day of independence; this is an original, tileable stand-in: a warm yellow
coat with slight brush variation and hundreds of first names and scribbles in
marker ink, written at random sizes and angles. The names are common given
names, not copied from photographs. Each mark is drawn at every wrapped
offset so the texture repeats seamlessly. 1024 px covers 1.6 m of letter.

    python3 tools/build_newborn_signatures.py
"""
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'godot' / 'assets' / 'textures' / 'newborn_signatures.png'
SIZE = 1024
NAMES = ['Arta', 'Besa', 'Driton', 'Ermal', 'Fatos', 'Genta', 'Ilir', 'Jeta', 'Kaltrina', 'Liridon', 'Mimoza',
         'Njomza', 'Shpend', 'Valon', 'Vlora', 'Zana', 'Arben', 'Blerta', 'Dardan', 'Edona', 'Flaka', 'Granit',
         'Hana', 'Ilirjana', 'Kushtrim', 'Lum', 'Mirlinda', 'Petrit', 'Qendrim', 'Rina', 'Shkelzen', 'Teuta',
         'Uran', 'Vesa', 'Yll', 'Agon', 'Blendi', 'Diellza', 'Era', 'Fisnik', 'Gresa', 'Lirije', 'Arianit',
         'KOSOVA', 'Prishtina', '17.02.2008', 'I love KS', 'Liria', 'Paqe', 'Rron', 'Albana', 'Endrit', 'Leart']
INKS = [(30, 26, 22), (40, 34, 28), (24, 30, 60), (120, 28, 24), (55, 45, 30), (20, 20, 20)]
FONTS = ['/usr/share/fonts/truetype/freefont/FreeSansOblique.ttf',
         '/usr/share/fonts/truetype/freefont/FreeSansBoldOblique.ttf',
         '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf']


def wrapped(base, mark, x, y):
    """Paste `mark` (RGBA) at x, y and at every wrapped copy."""
    for dx in (-SIZE, 0, SIZE):
        for dy in (-SIZE, 0, SIZE):
            base.paste(mark, (x + dx, y + dy), mark)


def main():
    rng = random.Random(2008)
    base = Image.new('RGBA', (SIZE, SIZE), (228, 178, 34, 255))
    # Brushed variation in the paint.
    grain = Image.effect_noise((SIZE, SIZE), 18).filter(ImageFilter.GaussianBlur(2.5))
    tint = Image.new('RGBA', (SIZE, SIZE), (255, 214, 80, 0))
    tint.putalpha(grain.point(lambda v: int(max(0, v - 110) * 0.6)))
    base.alpha_composite(tint)
    for _ in range(300):
        text = rng.choice(NAMES)
        size = rng.randint(14, 34)
        font = ImageFont.truetype(FONTS[0] if rng.random() < 0.8 else rng.choice(FONTS), size)
        ink = rng.choice(INKS) + (rng.randint(110, 200),)
        box = font.getbbox(text)
        mark = Image.new('RGBA', (box[2] + 12, box[3] + 12), (0, 0, 0, 0))
        ImageDraw.Draw(mark).text((6, 6), text, font=font, fill=ink)
        if rng.random() < 0.35:
            # An underline flourish under some names.
            d = ImageDraw.Draw(mark)
            y = mark.height - 5
            d.line([(4, y), (mark.width * 0.5, y - rng.randint(-4, 4)), (mark.width - 4, y)], fill=ink, width=2)
        mark = mark.rotate(rng.uniform(-35, 35), expand=True, resample=Image.BICUBIC)
        wrapped(base, mark, rng.randrange(SIZE), rng.randrange(SIZE))
    for _ in range(90):
        # Loose scribbles and hearts' worth of loops.
        mark = Image.new('RGBA', (90, 60), (0, 0, 0, 0))
        d = ImageDraw.Draw(mark)
        ink = rng.choice(INKS) + (rng.randint(120, 200),)
        pts = [(rng.randint(5, 85), rng.randint(5, 55)) for _ in range(rng.randint(3, 6))]
        d.line(pts, fill=ink, width=2, joint='curve')
        wrapped(base, mark, rng.randrange(SIZE), rng.randrange(SIZE))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    base.convert('RGB').save(OUT, optimize=True)
    print(f'{OUT} {OUT.stat().st_size // 1024} kB')


if __name__ == '__main__':
    main()
