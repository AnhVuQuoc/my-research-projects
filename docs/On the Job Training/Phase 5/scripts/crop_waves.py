#!/usr/bin/env python3
# Vu Quoc Anh (SE203519). Crops the GTKWave screenshots (waves/*.png) to the
# signal list and the wave window, for the guides. Rev 3.1: finds the left
# edge of the (black) wave window on its own, so views with other column
# widths (p5_07 to p5_10) crop correctly too.
import glob
from PIL import Image
for f in sorted(glob.glob('waves/p5_*.png')):
    if f.endswith('_crop.png'):
        continue
    im = Image.open(f).convert('RGB')
    w, h = im.size
    px = im.load()
    # left edge of the wave window: the leftmost run of 20 black pixels on
    # rows 140 to 600 (one row alone can be covered by a green clock trace)
    wave_x = w - 30
    for y in range(140, min(h - 1, 600), 5):
        for x in range(300, wave_x):
            if all(sum(px[x + k, y]) < 30 for k in range(20)):
                wave_x = min(wave_x, x)
                break
    # last row with dark text in the signal name column (light background)
    last = 140
    for y in range(140, h - 20):
        for x in range(300, max(301, wave_x - 30)):
            r, g, b = px[x, y]
            if r < 90 and g < 90 and b < 90:
                last = y
                break
    im.crop((282, 96, w - 12, min(h, last + 12))).save(f[:-4] + '_crop.png')
    print('cropped', f, '-> wave x', wave_x, ',', last + 12 - 96, 'px tall')
