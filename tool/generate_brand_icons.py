#!/usr/bin/env python3
"""由唯一的品牌源图生成 Muselo 各平台的全部图标。

源图：tool/brand/muselo-logo.png（1024x1024 RGBA 圆角方块，四角透明）。
换 logo 时只需替换这张图再重跑本脚本。

在项目根目录运行：
    uv run --with pillow --with numpy python -I tool/generate_brand_icons.py

产物（全部由源图派生，不读取其他素材）：
  应用内
    assets/images/muselo-logo.png         256 px，应用内 logo 兼 Linux 窗口图标
  Android
    mipmap-*/ic_launcher.png              传统图标（源图，保留圆角）
    mipmap-*/ic_launcher_round.png        传统圆形图标（铺满后用圆形遮罩）
    drawable-*/ic_launcher_background.png 自适应图标背景（源图渐变向外延展）
    drawable-*/ic_launcher_foreground.png 自适应图标前景（从渐变中反解出的图形）
    drawable-*/ic_launcher_monochrome.png 主题图标（图形剪影）
    drawable-*/muselo_notification_play.png 通知小图标（白色剪影）
  iOS
    Runner/Assets.xcassets/AppIcon.appiconset/*.png  铺满、不透明（无 alpha）
  macOS
    Runner/Assets.xcassets/AppIcon.appiconset/*.png  源图按 824/1024 网格摆放并加投影
  Windows
    runner/resources/app_icon.ico                    源图（保留圆角），16-256 px
  桌面托盘
    assets/desktop/tray/tray_icon.ico / .png        仅 PC 构建打包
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
# 应用内 logo 最大约显示 100pt，256 px 对高分屏已足够。
src.resize((256, 256), Image.LANCZOS).save(APP_LOGO, optimize=True)
px = np.asarray(src).astype(np.float64) / 255.0
rgb, alpha = px[..., :3], px[..., 3]

# 用平面 rgb = a + b*x + c*y 拟合背景渐变：只取四周边缘区域里完全不透明的像素，
# 迭代剔除残差超过 3/255 的点（图形部分），得到可外推的背景色模型。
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
    """归一化源图坐标处的背景色；坐标可超出 [0, 1]，此时按平面外推。"""
    d = np.stack([np.ones_like(u), u, v], -1)
    return np.clip(d @ coef, 0, 1)


bg = plane(xx, yy)

# 把每个像素看成图形色按 alpha 叠在背景上，反解出图形的 alpha（ga）与颜色（gf），得到透明底的前景。
# 比背景亮的按「混向白」算，比背景暗的按「混向黑」算；靠近透明边缘（圆角附近）的像素一律视为背景。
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

# 剪影 alpha 在 0.15–0.30 之间线性过渡：浅色的均衡器竖条（图形 alpha 约 0.4）也必须是实心的。
sil_a = np.clip((ga - 0.15) / 0.15, 0, 1)
silhouette = Image.fromarray(np.dstack([np.ones_like(rgb), sil_a]).__mul__(255).round().astype(np.uint8), 'RGBA')

# 铺满版：背景渐变延伸到四角后再叠上源图，iOS 与圆形图标都用它。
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

# 自适应图标层为 108dp，源图（1024）居中放在 1536 画布上，即占 72dp 的可见区域；背景按平面外推铺满整层。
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

# 通知小图标：裁出剪影的方形包围盒，四周各留 1/10 边距，只保留 alpha（白色）。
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

# macOS：圆角方块按 Apple 的 824/1024 图标网格摆放，下方加柔和投影
# （以 1024 画布计：黑色、约 35% 不透明、模糊 12 px、下移 10 px）。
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

# Windows：直接由源图生成多尺寸 .ico，四角保持透明。
src.save(WIN_ICO, sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
print(os.path.relpath(WIN_ICO, ROOT))

# 桌面托盘图标（Windows 用 .ico，Linux 用 .png），放在 assets/desktop/tray/，只打进 PC 构建。
TRAY = os.path.join(ROOT, 'assets/desktop/tray')
os.makedirs(TRAY, exist_ok=True)
src.save(os.path.join(TRAY, 'tray_icon.ico'), sizes=[(s, s) for s in (16, 20, 24, 32, 40, 48, 64)])
save(resized(src, 64), os.path.join(TRAY, 'tray_icon.png'))
print(os.path.relpath(TRAY, ROOT))
