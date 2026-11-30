#!/usr/bin/env python3
"""The race page's city photographs: godot/assets/backdrops/<city>.jpg.

Each is a freely licensed photograph from Wikimedia Commons, downloaded at
3840 px into tools/cache/backdrops/, cropped to 16:9 so the city's landmark
stands above where the menu's car turns on its podium (the left of the frame
lies under the race panel), lightly graded and saved at 1920 x 1080. The
game imports them lossy (tools/texture_budget.py): about 0.3 MB each in the
APK. Credits: Data.BACKDROPS and godot/assets/CREDITS.txt.

    python3 tools/build_city_backdrops.py
"""
import json
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from PIL import Image, ImageEnhance

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'tools' / 'cache' / 'backdrops'
OUT = ROOT / 'godot' / 'assets' / 'backdrops'
UA = 'vortex-assets/1.0 (open-source game; asset credits)'
API = 'https://commons.wikimedia.org/w/api.php'

# city: (Commons file, crop width as a share of the source's width or None for
# its full height, left edge and top edge as shares of the source)
PHOTOS = {
    # Diego Delso, CC BY-SA 3.0: Skanderbeg on his horse, the Et'hem Bey
    # mosque and the clock tower.
    'tirane': ('File:Monumento a Skanderbeg, Tirana, Albania, 2014-04-17, DD 02.JPG', 0.70, 0.004, 0.32),
    # Leeturtle, CC BY-SA 4.0: the palms of Lungomare and the bay.
    'vlore': ('File:Lungomare area in Vlorë, south Albania.jpg', 1.0, 0.0, 0.20),
    # Indrit Hoxhaj, CC BY-SA 2.0: from Rozafa over the Buna and the city.
    'shkoder': ('File:Shkoder Panorama 2016.jpg', None, 0.0, 0.0),
    # Shkelzen A. Rexha, CC0: the Resurrection Cathedral on its square.
    'korce': ('File:Katedralja e Korçes 01.jpg', 1.0, 0.0, 0.06),
    # Dr. Avishai Teicher, CC BY-SA 4.0: Mangalem under the castle hill.
    'berat': ('File:Berat, Mangalem quarter, Albania.JPG', 1.0, 0.0, 0.14),
    # Onixher, CC BY-SA 4.0: the stone roofs of the old town from the castle.
    'gjirokaster': ('File:Gjirokastër city.jpg', None, 0.068, 0.0),
    # Antoloji, CC BY-SA 4.0: the Painted Mosque and its minaret. Tetovë is
    # not in the APK yet; neither is its photograph (export_presets.cfg).
    'tetove': ('File:Šarena Mosque, Tetovo 2015.jpg', 1.0, 0.0, 0.08),
    # Diego Delso, CC BY-SA 3.0: the National Library's domes and lattice.
    'prishtine': ('File:Biblioteca Nacional, Pristina, Kosovo, 2014-04-15, DD 03.JPG', 1.0, 0.0, 0.0),
}


def fetch(url):
    for attempt in range(8):
        try:
            req = urllib.request.Request(url, headers={'User-Agent': UA})
            return urllib.request.urlopen(req, timeout=120).read()
        except urllib.error.HTTPError as e:
            if e.code != 429:
                raise
            time.sleep(10 * (attempt + 1))
    raise RuntimeError(url)


def source(city, title):
    path = CACHE / f'{city}.jpg'
    if path.exists():
        return path
    CACHE.mkdir(parents=True, exist_ok=True)
    query = urllib.parse.urlencode({'action': 'query', 'format': 'json', 'titles': title, 'prop': 'imageinfo',
                                    'iiprop': 'url', 'iiurlwidth': 3840})
    page = next(iter(json.loads(fetch(API + '?' + query))['query']['pages'].values()))
    info = page['imageinfo'][0]
    path.write_bytes(fetch(info.get('thumburl') or info['url']))
    time.sleep(3.0)
    return path


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for city, (title, wf, x0f, y0f) in PHOTOS.items():
        im = Image.open(source(city, title)).convert('RGB')
        W, H = im.size
        if wf is None:
            h = H
            w = int(round(h * 16 / 9))
        else:
            w = int(round(W * wf))
            h = int(round(w * 9 / 16))
        x0 = max(0, min(W - w, int(round(W * x0f))))
        y0 = max(0, min(H - h, int(round(H * y0f))))
        crop = im.crop((x0, y0, x0 + w, y0 + h)).resize((1920, 1080), Image.LANCZOS)
        crop = ImageEnhance.Contrast(crop).enhance(1.04)
        crop = ImageEnhance.Color(crop).enhance(1.06)
        crop.save(OUT / f'{city}.jpg', quality=84, optimize=True)
        print(f'{city}: {title} crop {x0},{y0} {w}x{h}')


if __name__ == '__main__':
    main()
