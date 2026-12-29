#!/usr/bin/env python3
"""渲染 Muselo 品牌主题的极光背景图（assets/theme_images/muselo_{light,dark}.jpg）。

主题配色现在由主题脚本维护（assets/themes/muselo*.js，基于 assets/script/theme-runtime.js 的
`muselo.palette`）。下面的 `*_theme()` 只作为最初调色板的推导参考保留，本脚本已不再写出任何主题数据。
修改主题脚本后，用 `node tool/render_builtin_themes.mjs` 刷新测试基准。

`muselo_white` 是纯白主题：不透明白色表面、中性灰阶、没有极光背景，玻璃质感的界面呈现为磨砂白而不带色调。

色阶公式（内置主题最初就是按此推导的）：
  浅色主题：dark-N  = primary * 0.9^(N/100)
            light-N = white - (white - primary) * 0.8^(N/100)，light-1000 = white
  深色主题：dark-N  = white - (white - primary) * 0.8^(N/100)   （趋向白色）
            light-N = primary * 0.9^(N/100)，light-1000 = 内容背景色
  alpha-N = 不透明度 1 - N/1000

在项目根目录运行：
    uv run --with pillow --with numpy python -I tool/generate_muselo_themes.py
"""
import os

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
IMAGES = os.path.join(ROOT, 'assets/theme_images')
STEPS = range(100, 1000, 100)


def rgb(c):
    return 'rgb(%d, %d, %d)' % tuple(c)


def rgba(c, a):
    return 'rgba(%d, %d, %d, %.2f)' % (c[0], c[1], c[2], a)


def rnd(v):
    return [int(np.floor(x + 0.5)) for x in v]


def ramp(primary, dark_fn, light_fn, light_1000):
    """生成主色的 dark/light 两条色阶及各级的 alpha 变体；light-1000 固定为 [light_1000]。"""
    colors = {'c-primary': rgb(primary)}
    for n in STEPS:
        colors['c-primary-alpha-%d' % n] = rgba(primary, 1 - n / 1000)
    for name, fn in (('dark', dark_fn), ('light', light_fn)):
        for n in list(STEPS) + [1000]:
            c = light_1000 if name == 'light' and n == 1000 else rnd(fn(np.array(primary, float), n / 100))
            key = 'c-primary-%s-%d' % (name, n)
            colors[key] = rgb(c)
            for a in STEPS:
                colors['%s-alpha-%d' % (key, a)] = rgba(c, 1 - a / 1000)
    return colors


def greys(lo, hi, tint):
    """生成 c-000 到 c-1000（步长 50）的灰阶，由 lo 渐变到 hi，并按 tint 比例略微偏向品牌紫。"""
    out = {}
    for i, n in enumerate(range(0, 1001, 50)):
        t = i / 20
        c = np.array(lo, float) * (1 - t) + np.array(hi, float) * t
        c = c * (1 - tint) + np.array([92, 70, 190], float) * tint
        out['c-%03d' % n if n < 1000 else 'c-1000'] = rgb(rnd(c))
    return out


def light_theme():
    primary = [108, 76, 230]
    colors = ramp(primary,
                  lambda p, k: p * 0.9 ** k,
                  lambda p, k: 255 - (255 - p) * 0.8 ** k,
                  [255, 255, 255])
    colors['c-theme'] = rgb(primary)
    colors.update(greys([255, 255, 255], [30, 27, 46], 0.04))
    return {
        'id': 'muselo', 'name': 'Muselo', 'isDark': False, 'isCustom': False,
        'config': {
            'themeColors': colors,
            'extInfo': {
                'c-app-background': 'var(c-primary-light-600-alpha-700)',
                'c-main-background': 'rgba(255, 255, 255, 0.42)',
                'bg-image': 'muselo_light.jpg',
                'bg-image-position': 'center',
                'bg-image-size': 'cover',
                'c-badge-primary': 'var(c-primary)',
                'c-badge-secondary': '#3b6cf0',
                'c-badge-tertiary': '#e7aa36',
            },
        },
    }


def dark_theme():
    primary = [176, 156, 255]
    base = [24, 21, 44]
    colors = ramp(primary,
                  lambda p, k: 255 - (255 - p) * 0.8 ** k,
                  lambda p, k: np.maximum(p * 0.9 ** k, base),
                  base)
    colors['c-theme'] = rgb([70, 58, 128])
    colors.update(greys([86, 82, 110], [255, 255, 255], 0.0))
    return {
        'id': 'muselo_dark', 'name': 'Muselo 夜', 'isDark': True, 'isCustom': False,
        'config': {
            'themeColors': colors,
            'extInfo': {
                'c-app-background': 'rgba(0, 0, 0, 0)',
                'c-main-background': 'rgba(14, 12, 30, 0.38)',
                'bg-image': 'muselo_dark.jpg',
                'bg-image-position': 'center',
                'bg-image-size': 'cover',
                'c-badge-primary': 'var(c-primary-dark-200)',
                'c-badge-secondary': 'var(c-primary)',
                'c-badge-tertiary': 'var(c-primary-dark-300)',
            },
        },
    }


def white_theme():
    """纯白主题：白色底、中性灰阶，强调色仍为品牌紫，不使用极光背景图。"""
    primary = [99, 66, 226]
    colors = ramp(primary,
                  lambda p, k: p * 0.9 ** k,
                  lambda p, k: 255 - (255 - p) * 0.8 ** k,
                  [255, 255, 255])
    colors['c-theme'] = rgb([255, 255, 255])
    colors.update(greys([255, 255, 255], [24, 24, 26], 0.0))
    return {
        'id': 'muselo_white', 'name': '纯白', 'isDark': False, 'isCustom': False,
        'config': {
            'themeColors': colors,
            'extInfo': {
                'c-app-background': 'rgb(255, 255, 255)',
                'c-main-background': 'rgba(255, 255, 255, 0.92)',
                'bg-image': '',
                'bg-image-position': 'center',
                'bg-image-size': 'cover',
                'c-badge-primary': 'var(c-primary)',
                'c-badge-secondary': '#3b6cf0',
                'c-badge-tertiary': '#e7aa36',
            },
        },
    }


def aurora(path, base_top, base_bottom, blobs, size=(1080, 2340)):
    """在上下渐变的底色上叠加若干高斯色斑并轻微模糊，最后加固定种子的细噪点（避免色带），保存为 JPEG。

    blobs 每项为 (cx, cy, r, color, strength)：中心与半径都按图宽高归一化，strength 是中心处的混合比例。
    """
    w, h = size
    y = np.linspace(0, 1, h)[:, None, None]
    img = np.array(base_top, float) * (1 - y) + np.array(base_bottom, float) * y
    img = np.broadcast_to(img, (h, w, 3)).copy()
    yy, xx = np.mgrid[0:h, 0:w]
    for (cx, cy, r, color, strength) in blobs:
        d = ((xx - cx * w) ** 2 + (yy - cy * h) ** 2) / (r * w) ** 2
        a = strength * np.exp(-d)[..., None]
        img = img * (1 - a) + np.array(color, float) * a
    out = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(6))
    noise = np.random.default_rng(7).normal(0, 1.6, (h, w, 1))
    out = Image.fromarray(np.clip(np.asarray(out, float) + noise, 0, 255).astype(np.uint8))
    out.save(path, quality=88, optimize=True, progressive=True)
    print(os.path.relpath(path, ROOT))


def main():
    aurora(os.path.join(IMAGES, 'muselo_light.jpg'), [244, 241, 255], [226, 234, 255], [
        (0.12, 0.10, 0.55, [196, 172, 255], 0.75),
        (0.95, 0.30, 0.50, [158, 196, 255], 0.70),
        (0.20, 0.62, 0.55, [215, 196, 255], 0.55),
        (0.85, 0.88, 0.55, [150, 170, 255], 0.65),
        (0.50, 0.45, 0.35, [255, 236, 250], 0.45),
    ])
    aurora(os.path.join(IMAGES, 'muselo_dark.jpg'), [20, 16, 44], [10, 12, 30], [
        (0.10, 0.12, 0.55, [92, 52, 200], 0.70),
        (0.95, 0.35, 0.50, [38, 78, 200], 0.65),
        (0.25, 0.70, 0.55, [70, 40, 150], 0.55),
        (0.85, 0.92, 0.50, [30, 60, 170], 0.60),
    ])


if __name__ == '__main__':
    main()
