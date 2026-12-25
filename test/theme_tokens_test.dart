import 'dart:convert';
import 'dart:io';

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/theme/theme.dart';
import 'package:muselo/theme/appearance.dart';
import 'package:muselo/theme/tokens/colors.dart';
import 'package:muselo/theme/tokens/controls.dart';
import 'package:muselo/theme/tokens/glass.dart';

Map<String, dynamic> _active(Map<String, dynamic> theme) {
  final config = theme['config'] as Map<String, dynamic>;
  final c = Map<String, dynamic>.from(config['themeColors'] as Map);
  final ext = Map<String, dynamic>.from(config['extInfo'] as Map);
  for (final k in ext.keys.toList()) {
    final v = ext[k];
    if (v is String && v.startsWith('var(')) ext[k] = c[v.substring(4, v.length - 1)];
  }
  return {
    'id': theme['id'],
    'isDark': theme['isDark'] == true,
    ...c,
    ...ext,
    'c-font': c['c-850'],
    'c-font-label': c['c-450'],
    'c-primary-font': c['c-primary'],
    'c-button-background': c['c-primary-light-400-alpha-700'],
    'c-button-background-active': c['c-primary-light-100-alpha-600'],
    'c-primary-background-active': c['c-primary-light-100-alpha-800'],
    'c-primary-input-background': c['c-primary-light-400-alpha-700'],
    'c-content-background': c['c-primary-light-1000'],
    'c-border-background': c['c-primary-light-100-alpha-700'],
  };
}

void main() {
  final themes = (jsonDecode(File('test/fixtures/builtin_themes.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();

  test('every built-in theme meets text and non-text contrast', () {
    expect(themes, isNotEmpty);
    for (final t in themes) {
      final c = MuseloColors.of(MuseloTheme(_active(t)));
      final id = t['id'];
      expect(MuseloColors.contrast(c.label, c.background), greaterThanOrEqualTo(kTextContrast), reason: '$id label');
      expect(MuseloColors.contrast(c.labelSecondary, c.background), greaterThanOrEqualTo(kTextContrast), reason: '$id secondary');
      expect(MuseloColors.contrast(c.labelTertiary, c.background), greaterThanOrEqualTo(kNonTextContrast), reason: '$id tertiary');
      expect(MuseloColors.contrast(c.accent, c.background), greaterThanOrEqualTo(kTextContrast), reason: '$id accent');
      expect(MuseloColors.contrast(c.badgeTertiary, c.background), greaterThanOrEqualTo(kTextContrast), reason: '$id badge');
      expect(MuseloColors.contrast(c.onAccent, c.accentSolid), greaterThanOrEqualTo(kNonTextContrast), reason: '$id onAccent');
    }
  });

  test('PC player bar: accent and secondary text stay readable on its raised surface', () {
    for (final t in themes) {
      final c = MuseloColors.of(MuseloTheme(_active(t)));
      // 复现 DesktopPlayerBar 的底色：surface 叠在 90% 不透明的内容底色上，再合成到窗口的纯黑或纯白背景上。
      final bar = Color.alphaBlend(
        Color.alphaBlend(c.surface, c.background.withValues(alpha: 0.9)),
        c.isDark ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
      );
      final id = t['id'];
      expect(MuseloColors.contrast(c.accent, bar), greaterThanOrEqualTo(kTextContrast), reason: '$id accent');
      expect(MuseloColors.contrast(c.labelSecondary, bar), greaterThanOrEqualTo(kTextContrast), reason: '$id secondary');
    }
  });

  test('a too-light accent darkens along the theme ramp, keeping its hue', () {
    final orange = MuseloTheme(_active(themes.firstWhere((t) => t['id'] == 'orange')));
    final c = MuseloColors.of(orange);
    // 原色 #f5ab35 在白底上对比度不足 4.5:1，accent 应取深色阶中第一个达标的色值，
    // 而不是混向正文灰得到的土色。
    expect(orange.color('c-primary'), isNot(c.accent));
    expect([for (final s in [100, 200, 300, 400, 500, 600, 700, 800, 900]) orange.color('c-primary-dark-$s')], contains(c.accent));
    expect(c.accentSolid, orange.color('c-primary'));
  });

  test('tokens are cached per theme instance and rebuilt on theme change', () {
    final a = MuseloTheme(_active(themes.first));
    expect(identical(MuseloColors.of(a), MuseloColors.of(a)), isTrue);
    final b = MuseloTheme(_active(themes[1]));
    expect(MuseloColors.of(b).isDark, themes[1]['isDark'] == true);
  });

  test('theme colours that already pass are kept unchanged', () {
    for (final id in ['muselo', 'muselo_dark', 'muselo_white']) {
      final theme = MuseloTheme(_active(themes.firstWhere((t) => t['id'] == id)));
      final c = MuseloColors.of(theme);
      expect(c.label, theme.color('c-font'), reason: id);
      expect(c.accent, theme.color('c-primary-font'), reason: id);
    }
  });

  test('script colors override semantic tokens; omitted keys keep defaults', () {
    final base = _active(themes.first);
    final plain = MuseloColors.of(MuseloTheme(base));
    final custom = MuseloColors.of(MuseloTheme({
      ...base,
      'colors': {'favorite': 'rgb(1, 2, 3)', 'toast': 'rgba(10, 20, 30, 0.5)'},
    }));
    expect(custom.favorite, const Color(0xFF010203));
    expect(custom.toastBackground.a, closeTo(0.5, 0.01));
    expect(custom.separator, plain.separator);
    expect(custom.accent, plain.accent);
  });

  test('lyric and text shadow colours accept script overrides', () {
    final base = _active(themes.first);
    final custom = MuseloColors.of(MuseloTheme({
      ...base,
      'colors': {'lyricActive': '#ff0000', 'lyricInactive': 'rgb(0, 255, 0)', 'textShadow': 'rgba(0, 0, 255, 0.25)'},
    }));
    expect(custom.lyricActive, const Color(0xFFFF0000));
    expect(custom.lyricInactive, const Color(0xFF00FF00));
    expect(custom.textShadow.a, closeTo(0.25, 0.01));
    expect(MuseloColors.of(MuseloTheme(base)).textShadow.a, greaterThan(0));
  });

  test('control style defaults to iOS, rejects unknown values and clamps lyric dim', () {
    final d = MuseloControlStyle.parse(null, null);
    expect(d.chip, MuseloChipStyle.tinted);
    expect(d.headerButtons, MuseloHeaderButtonStyle.glass);
    expect(d.headerTiles, isFalse);
    expect(d.progress, MuseloProgressStyle.ios);
    expect(d.lyricDim, 0.6);
    final c = MuseloControlStyle.parse(
      {'chip': 'outline', 'headerButtons': 'plain', 'headerTiles': true},
      {'progress': 'classic', 'lyricDim': 5},
    );
    expect(c.chip, MuseloChipStyle.outline);
    expect(c.headerButtons, MuseloHeaderButtonStyle.plain);
    expect(c.headerTiles, isTrue);
    expect(c.progress, MuseloProgressStyle.classic);
    expect(c.lyricDim, 1);
    final bad = MuseloControlStyle.parse({'chip': 'neon', 'headerTiles': 'yes'}, {'progress': 3, 'lyricDim': 0});
    expect(bad.chip, MuseloChipStyle.tinted);
    expect(bad.headerTiles, isFalse);
    expect(bad.progress, MuseloProgressStyle.ios);
    expect(bad.lyricDim, 0.2);
    expect(MuseloControlStyle.parse(null, {'lyricDim': double.nan}).lyricDim, 0.6);
  });

  test('glass style defaults match the original liquid glass and clamp input', () {
    const d = MuseloGlassStyle();
    expect(MuseloGlassStyle.parse(null).blur, d.blur);
    expect(d.alpha(0.4), 0.4);
    final g = MuseloGlassStyle.parse({'blur': 99, 'density': 1, 'sheen': false, 'flat': true});
    expect(g.blur, 40);
    expect(g.sheen, isFalse);
    expect(g.samplesBackdrop, isFalse);
    expect(g.alpha(0.2), 1);
    expect(MuseloGlassStyle.parse({'density': -1}).alpha(0.4), 0);
  });

  test('appearance clamps shape, motion and icon style and resets to defaults', () {
    applyAppearance({
      'shape': {'radius': 5, 'spacing': 0.1},
      'motion': {'scale': -1},
      'icons': {'style': 'fill'},
    });
    expect(museloAppearance.radiusScale, 2);
    expect(museloAppearance.spacingScale, 0.75);
    expect(museloAppearance.motionScale, 0);
    expect(museloAppearance.iconStyle, 'fill');
    expect(applyAppearance({}), isTrue);
    expect(museloAppearance.radiusScale, 1);
    expect(museloAppearance.iconStyle, 'default');
    expect(applyAppearance({}), isFalse);
  });
}
