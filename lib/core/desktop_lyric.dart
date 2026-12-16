import 'dart:ui' show Color;

import '../config/global_data.dart';
import '../config/legacy_values.dart' show legacyTruthy;
import '../utils/legacy_undefined.dart';
import '../plugins/player/utils.dart' show getPosition;
import '../store/player/state.dart';
import '../store/setting/state.dart';
import '../theme/color_parser.dart';
import '../theme/theme.dart';
import '../theme/tokens/tokens.dart';
import '../utils/index.dart' show langS2T, initS2T;
import '../utils/native_modules/lyric_desktop.dart' as native;

export '../utils/native_modules/lyric_desktop.dart' show onLyricLinePlay;

dynamic _s(String key) => settingState.setting[key];

/// 桌面歌词颜色设置的「跟随主题」取值：已播放取主题 lyric.played（缺省为强调色实底），
/// 未播放 / 描影取主题 lyric.unplayed / lyric.shadow（缺省为白色 / 半透明黑）。
const desktopLyricThemeColor = 'theme';

const _colorKeys = (
  unplay: 'desktopLyric.style.lyricUnplayColor',
  played: 'desktopLyric.style.lyricPlayedColor',
  shadow: 'desktopLyric.style.lyricShadowColor',
);

/// 原生端只认 #RRGGBB 与 rgb[a](整数, 整数, 整数[, 小数])。
String _rgba(Color c) =>
    'rgba(${(c.r * 255).round()}, ${(c.g * 255).round()}, ${(c.b * 255).round()}, ${double.parse(c.a.toStringAsFixed(3))})';

String _themeColor(String key) {
  final theme = activeThemeNotifier.value;
  final lyric = theme.raw['lyric'];
  Color? pick(String k) {
    if (lyric is! Map) return null;
    final v = lyric[k];
    if (v == null || v == '') return null;
    final c = parseColor(v.toString());
    return c.a == 0 ? null : c;
  }

  if (key == _colorKeys.played) return _rgba(pick('played') ?? theme.tokens.accentSolid);
  if (key == _colorKeys.shadow) return _rgba(pick('shadow') ?? const Color(0x99000000));
  return _rgba(pick('unplayed') ?? const Color(0xFFFFFFFF));
}

/// 取颜色设置并把「跟随主题」解析成具体颜色。
String? _color(String key, [String? value]) {
  final v = value ?? _s(key)?.toString();
  return v == desktopLyricThemeColor ? _themeColor(key) : v;
}

bool _followListening = false;

/// 主题切换时，若有颜色设为跟随主题且桌面歌词开启，重新下发颜色。
void _ensureThemeFollow() {
  if (_followListening) return;
  _followListening = true;
  activeThemeNotifier.addListener(() {
    if (!legacyTruthy(_s('desktopLyric.enable'))) return;
    final follows = [_colorKeys.unplay, _colorKeys.played, _colorKeys.shadow].any((k) => _s(k) == desktopLyricThemeColor);
    if (follows) setDesktopLyricColor(null, null, null).ignore();
  });
}

Future<void> _syncLyricAndPlay() async {
  dynamic lrc = legacyProperty(playerState.musicInfo, 'lrc');
  if (legacyNullish(lrc)) lrc = '';
  dynamic tlrc = legacyProperty(playerState.musicInfo, 'tlrc');
  if (legacyNullish(tlrc)) tlrc = '';
  dynamic rlrc = legacyProperty(playerState.musicInfo, 'rlrc');
  if (legacyNullish(rlrc)) rlrc = '';
  if (legacyTruthy(_s('player.isS2t'))) {
    await initS2T();
    lrc = langS2T(lrc);
    tlrc = langS2T(tlrc);
  }
  await native.setLyric(lrc, tlrc, rlrc);
  if (playerState.isPlay && muselo.gettingUrlId.isEmpty) {
    getPosition().then((position) => native.play(position * 1000)).ignore();
  }
}

Future<void> showDesktopLyric() async {
  _ensureThemeFollow();
  await native.showDesktopLyricView(
    isShowToggleAnima: _s('desktopLyric.showToggleAnima'),
    isSingleLine: _s('desktopLyric.isSingleLine'),
    isLock: _s('desktopLyric.isLock'),
    unplayColor: _color(_colorKeys.unplay),
    playedColor: _color(_colorKeys.played),
    shadowColor: _color(_colorKeys.shadow),
    opacity: _s('desktopLyric.style.opacity'),
    textSize: _s('desktopLyric.style.fontSize'),
    width: _s('desktopLyric.width'),
    maxLineNum: _s('desktopLyric.maxLineNum'),
    positionX: _s('desktopLyric.position.x'),
    positionY: _s('desktopLyric.position.y'),
    textPositionX: _s('desktopLyric.textPosition.x'),
    textPositionY: _s('desktopLyric.textPosition.y'),
  );
  await _syncLyricAndPlay();
}

Future<void> hideDesktopLyric() => native.hideDesktopLyricView();

Future<void> playDesktopLyric(num time) => native.play(time);
Future<void> pauseDesktopLyric() => native.pause();
Future<void> setDesktopLyric(
  dynamic lyric,
  dynamic translation,
  dynamic romalrc,
) => native.setLyric(lyric, translation, romalrc);
Future<void> setDesktopLyricPlaybackRate(dynamic rate) =>
    native.setPlaybackRate(rate);
Future<void> toggleDesktopLyricTranslation(dynamic isShow) =>
    native.toggleTranslation(isShow);
Future<void> toggleDesktopLyricRoma(dynamic isShow) =>
    native.toggleRoma(isShow);
Future<void> toggleDesktopLyricLock(bool isLock) => native.toggleLock(isLock);

Future<void> setDesktopLyricColor(
  String? unplayColor,
  String? playedColor,
  String? shadowColor,
) {
  return native.setColor(
    _color(_colorKeys.unplay, unplayColor),
    _color(_colorKeys.played, playedColor),
    _color(_colorKeys.shadow, shadowColor),
  );
}

Future<void> setDesktopLyricAlpha(num alpha) => native.setAlpha(alpha);
Future<void> setDesktopLyricTextSize(num size) => native.setTextSize(size);
Future<void> setShowDesktopLyricToggleAnima(bool isShow) =>
    native.setShowToggleAnima(isShow);
Future<void> setDesktopLyricSingleLine(bool isSingleLine) =>
    native.setSingleLine(isSingleLine);
Future<void> setDesktopLyricMaxLineNum(num maxLineNum) =>
    native.setMaxLineNum(maxLineNum);
Future<void> setDesktopLyricWidth(num width) => native.setWidth(width);

Future<void> setDesktopLyricTextPosition(String? x, String? y) {
  return native.setLyricTextPosition(
    x ?? _s('desktopLyric.textPosition.x') as String,
    y ?? _s('desktopLyric.textPosition.y') as String,
  );
}

Future<void> checkDesktopLyricOverlayPermission() =>
    native.checkOverlayPermission();
Future<void> openDesktopLyricOverlayPermissionActivity() =>
    native.openOverlayPermissionActivity();
final onDesktopLyricPositionChange = native.onPositionChange;

Future<void> showRemoteLyric(bool isSend) async {
  await native.setSendLyricTextEvent(isSend);
  if (isSend) await _syncLyricAndPlay();
}
