#!/usr/bin/env python3
"""Generate a Catppuccin Mocha desktop wallpaper sized for the MRR-W29 panel.

The tablet runs 1600x2560 physical at scale 2, i.e. an 800x1280 logical portrait
desktop.  Glassmorphism needs something with colour behind the translucent
panels; the previous wallpaper was almost black, so every blur looked flat.

Palette: Catppuccin Mocha (base 1e1e2e, mauve cba6f7, blue 89b4fa, teal 94e2d5,
pink f5c2e7, lavender b4befe).
"""
from PIL import Image, ImageDraw, ImageFilter

W, H = 1600, 2560
BASE = (30, 30, 46)
BLOBS = [
    # (cx, cy, radius, colour, strength)
    (0.18, 0.12, 0.62, (203, 166, 247), 0.55),   # mauve, top-left
    (0.92, 0.28, 0.55, (137, 180, 250), 0.45),   # blue, top-right
    (0.10, 0.62, 0.58, (148, 226, 213), 0.28),   # teal, mid-left
    (0.86, 0.86, 0.66, (245, 194, 231), 0.32),   # pink, bottom-right
    (0.45, 0.45, 0.75, (180, 190, 254), 0.16),   # lavender wash, centre
]

img = Image.new("RGB", (W, H), BASE)

# Additive radial gradients, drawn at 1/4 resolution and upscaled: the result is
# a smooth gradient and it keeps the per-pixel loop cheap.
small = (W // 4, H // 4)
canvas = Image.new("RGB", small, (0, 0, 0))
for cx, cy, r, colour, strength in BLOBS:
    layer = Image.new("RGB", small, (0, 0, 0))
    px = layer.load()
    w, h = small
    sx, sy, sr = cx * w, cy * h, r * min(w, h)
    x0, x1 = max(0, int(sx - sr)), min(w, int(sx + sr))
    y0, y1 = max(0, int(sy - sr)), min(h, int(sy + sr))
    for y in range(y0, y1):
        dy = (y - sy) / sr
        for x in range(x0, x1):
            dx = (x - sx) / sr
            d = dx * dx + dy * dy
            if d >= 1.0:
                continue
            f = (1.0 - d) ** 2 * strength
            px[x, y] = (int(colour[0] * f), int(colour[1] * f), int(colour[2] * f))
    layer = layer.filter(ImageFilter.GaussianBlur(small[0] // 40))
    canvas = Image.blend(canvas, Image.new("RGB", small, (0, 0, 0)), 0.0)
    c = canvas.load()
    l = layer.load()
    for y in range(h):
        for x in range(w):
            a, b = c[x, y], l[x, y]
            c[x, y] = (min(255, a[0] + b[0]), min(255, a[1] + b[1]), min(255, a[2] + b[2]))

canvas = canvas.resize((W, H), Image.BICUBIC).filter(ImageFilter.GaussianBlur(90))

# Screen-blend the glow over the base colour.
base = Image.new("RGB", (W, H), BASE)
out = Image.blend(base, canvas, 0.85)

# Gentle vertical vignette so the top bar and dock sit on calmer colour.
vign = Image.new("L", (1, H))
vp = vign.load()
for y in range(H):
    t = y / (H - 1)
    vp[0, y] = int(255 * (0.72 + 0.28 * (1 - abs(t - 0.5) * 2) ** 0.5))
vign = vign.resize((W, H))
out = Image.composite(out, Image.new("RGB", (W, H), (17, 17, 27)), vign)

out.save("out/wallpaper/catppuccin-touch-1600x2560.png", optimize=True)
print("written")
