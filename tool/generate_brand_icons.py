#!/usr/bin/env python3
"""Generate every Muselo platform icon from the single brand source.

Source of truth: tool/brand/muselo-logo.png (1024x1024 RGBA, rounded square
with transparent corners and a flat white background, blue gradient headphones
around a dark M). To change the logo, replace that file and rerun this script.

Run from the project root:
    uv run --with pillow --with numpy python -I tool/generate_brand_icons.py

Outputs (all derived from the source, nothing else is used):
  App
    assets/images/muselo-logo.png         256 px in-app logo and Linux window icon
  Android
    mipmap-*/ic_launcher.png              legacy icon (source, rounded corners kept)
    mipmap-*/ic_launcher_round.png        legacy round icon (full-bleed, circle mask)
    drawable-*/ic_launcher_background.png adaptive background (source gradient, extended)
    drawable-*/ic_launcher_foreground.png adaptive foreground (glyph un-blended from gradient)
    drawable-*/ic_launcher_monochrome.png adaptive themed icon (glyph silhouette)
    drawable-*/muselo_notification_play.png notification small icon (white silhouette)
  iOS
    Runner/Assets.xcassets/AppIcon.appiconset/*.png  full-bleed, opaque (no alpha)
  macOS
    Runner/Assets.xcassets/AppIcon.appiconset/*.png  source on the 824/1024 icon grid + drop shadow
  Windows
    runner/resources/app_icon.ico                    source (rounded corners kept), 16-256 px
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
SRC = os.path.join(ROOT, 'tool/brand/muselo-logo.png')
APP_LOGO = os.path.join(ROOT, 'assets/images/muselo-logo.png')
RES = os.path.join(ROOT, 'android/app/src/main/res')
APPICON = os.path.join(ROOT, 'ios/Runner/Assets.xcassets/AppIcon.appiconset')
MAC_APPICON = os.path.join(ROOT, 'macos/Runner/Assets.xcassets/AppIcon.appiconset')
WIN_ICO = os.path.join(ROOT, 'windows/runner/resources/app_icon.ico')

DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}

src = Image.open(SRC).convert('RGBA')
if src.size[0] != src.size[1]:
    sys.exit('muselo-logo.png must be square')
N = src.size[0]
# 应用内 logo 最大显示约 100pt，256 px 足够高分屏使用。
src.resize((256, 256), Image.LANCZOS).save(APP_LOGO, optimize=True)
px = np.asarray(src).astype(np.float64) / 255.0
rgb, alpha = px[..., :3], px[..., 3]

yy, xx = np.mgrid[0:N, 0:N] / (N - 1)
design = np.stack([np.ones_like(xx), xx, yy], -1)
outside = np.ones((N, N), bool)
outside[int(N * 0.14):int(N * 0.86), int(N * 0.14):int(N * 0.86)] = False
cand = (alpha > 0.999) & outside
coef = None
for _ in range(4):
    A = design[cand]
    coef = np.linalg.lstsq(A, rgb[cand], rcond=None)[0]
    resid = np.abs(design @ coef - rgb).max(-1)
    cand = (alpha > 0.999) & (resid < 3 / 255)


def plane(u, v):
    """Background colour at normalised source coords (may extrapolate)."""
    d = np.stack([np.ones_like(u), u, v], -1)
    return np.clip(d @ coef, 0, 1)


bg = plane(xx, yy)

eps = 1e-6
TOL = 2 / 255
up = np.where(rgb - bg > TOL, (rgb - bg) / np.maximum(1 - bg, TOL), 0)
down = np.where(bg - rgb > TOL, (bg - rgb) / np.maximum(bg, eps), 0)
ga = np.clip(np.maximum(up, down).max(-1), 0, 1)
inner = np.asarray(src.getchannel('A').filter(ImageFilter.MinFilter(25))) == 255
ga[~inner] = 0
gf = np.where(ga[..., None] > eps, (rgb - (1 - ga[..., None]) * bg) / np.maximum(ga[..., None], eps), 0)
gf = np.clip(gf, 0, 1)
glyph = Image.fromarray(np.dstack([gf, ga]).__mul__(255).round().astype(np.uint8), 'RGBA')

# Ramp 0.15-0.30: the light equalizer bars (glyph alpha ~0.4) must stay solid.
sil_a = np.clip((ga - 0.15) / 0.15, 0, 1)
silhouette = Image.fromarray(np.dstack([np.ones_like(rgb), sil_a]).__mul__(255).round().astype(np.uint8), 'RGBA')

full = Image.fromarray((np.dstack([bg, np.ones_like(alpha)]) * 255).round().astype(np.uint8), 'RGBA')
full.alpha_composite(src)


def resized(img, size):
    return img.resize((size, size), Image.LANCZOS)


def save(img, path, mode=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if mode:
        img = img.convert(mode)
    img.save(path, optimize=True)
    print(os.path.relpath(path, ROOT))


yy_c, xx_c = np.mgrid[0:N, 0:N] + 0.5
r = np.hypot(xx_c - N / 2, yy_c - N / 2)
circle = np.clip(N / 2 - r + 0.5, 0, 1)
round_px = np.asarray(full).copy()
round_px[..., 3] = (circle * 255).round().astype(np.uint8)
round_icon = Image.fromarray(round_px, 'RGBA')
for d, s in DENSITIES.items():
    px48 = round(48 * s)
    save(resized(src, px48), f'{RES}/mipmap-{d}/ic_launcher.png')
    save(resized(round_icon, px48), f'{RES}/mipmap-{d}/ic_launcher_round.png')

CANVAS = 1536
off = (CANVAS - N) // 2
cy, cx = np.mgrid[0:CANVAS, 0:CANVAS] + 0.5
bg_canvas = plane((cx - off - 0.5) / (N - 1), (cy - off - 0.5) / (N - 1))
bg_layer = Image.fromarray((bg_canvas * 255).round().astype(np.uint8), 'RGB')
fg_layer = Image.new('RGBA', (CANVAS, CANVAS))
fg_layer.paste(glyph, (off, off))
mono_layer = Image.new('RGBA', (CANVAS, CANVAS))
mono_layer.paste(silhouette, (off, off))
for d, s in DENSITIES.items():
    px108 = round(108 * s)
    save(resized(bg_layer, px108), f'{RES}/drawable-{d}/ic_launcher_background.png')
    save(resized(fg_layer, px108), f'{RES}/drawable-{d}/ic_launcher_foreground.png')
    save(resized(mono_layer, px108), f'{RES}/drawable-{d}/ic_launcher_monochrome.png')

ys, xs = np.nonzero(sil_a > 0)
x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
side = max(x1 - x0, y1 - y0)
content = silhouette.crop((x0 + (x1 - x0 - side) // 2, y0 + (y1 - y0 - side) // 2,
                           x0 + (x1 - x0 - side) // 2 + side, y0 + (y1 - y0 - side) // 2 + side))
pad = round(side * 2 / 20)
note = Image.new('RGBA', (side + 2 * pad, side + 2 * pad))
note.paste(content, (pad, pad))
for d, s in DENSITIES.items():
    small = resized(note, round(24 * s))
    a = small.getchannel('A')
    save(Image.merge('LA', (Image.new('L', small.size, 255), a)), f'{RES}/drawable-{d}/muselo_notification_play.png')

with open(os.path.join(APPICON, 'Contents.json')) as f:
    images = json.load(f)['images']
for item in images:
    size = float(item['size'].split('x')[0]) * float(item['scale'].rstrip('x'))
    save(resized(full, round(size)), os.path.join(APPICON, item['filename']), 'RGB')

# macOS: the rounded-square source sits on Apple's 824/1024 icon grid with a soft
# drop shadow below it (black, ~35% opacity, 12 px blur, 10 px down at 1024).
MAC_N, MAC_BODY = 1024, 824
body = resized(src, MAC_BODY)
mac_off = (MAC_N - MAC_BODY) // 2
shadow_mask = Image.new('L', (MAC_N, MAC_N))
shadow_mask.paste(body.getchannel('A'), (mac_off, mac_off + 10))
shadow_mask = shadow_mask.filter(ImageFilter.GaussianBlur(12)).point(lambda v: round(v * 0.35))
mac = Image.merge('RGBA', (*[Image.new('L', (MAC_N, MAC_N))] * 3, shadow_mask))
mac.alpha_composite(body, (mac_off, mac_off))
with open(os.path.join(MAC_APPICON, 'Contents.json')) as f:
    mac_files = {item['filename'] for item in json.load(f)['images']}
for name in sorted(mac_files):
    size = int(name.rsplit('_', 1)[1].split('.')[0])
    save(resized(mac, size), os.path.join(MAC_APPICON, name))

# Windows: multi-size .ico straight from the source (corners stay transparent).
src.save(WIN_ICO, sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
print(os.path.relpath(WIN_ICO, ROOT))

# Desktop tray icon (Windows .ico / Linux .png), bundled as assets/desktop/tray/ for PC builds only.
TRAY = os.path.join(ROOT, 'assets/desktop/tray')
os.makedirs(TRAY, exist_ok=True)
src.save(os.path.join(TRAY, 'tray_icon.ico'), sizes=[(s, s) for s in (16, 20, 24, 32, 40, 48, 64)])
save(resized(src, 64), os.path.join(TRAY, 'tray_icon.png'))
print(os.path.relpath(TRAY, ROOT))
