import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/widgets.dart';

import '../config/constant.dart';
import '../core/player/player.dart';
import '../core/player/temp_play_list.dart';
import '../lang/i18n.dart';
import '../models/types.dart';
import '../store/player/state.dart';
import '../theme/theme.dart';
import '../theme/tokens/tokens.dart';
import '../utils/frame.dart';
import '../utils/index.dart' show toNewMusicInfo;
import '../utils/music_sdk/index.dart' show searchMusicEachSource;
import '../utils/pixel_ratio.dart';
import '../utils/platform_features.dart' show isDesktopPlatform;
import 'common/button.dart';
import 'common/icon.dart';
import 'common/popup.dart';
import 'common/text.dart';
import 'glass/glass_segmented.dart';
import 'ios/ios_checkmark.dart';
import 'ios/ios_list.dart';
import 'ios/ios_sheet.dart' show IosSheetDetents;
import 'ios/ios_theme.dart';
import 'source_selector.dart' show SourceNameTypeBuilder;

/// 换源面板底部的一个操作按钮。[onPress] 接收用户选中的结果，返回 true 时关闭面板。
class MusicToggleAction {
  final String label;
  final bool primary;
  final Future<bool> Function(MusicInfo picked) onPress;
  const MusicToggleAction({required this.label, required this.onPress, this.primary = false});
}

/// 单个源的搜索状态。
enum _Load { loading, done, error }

/// 单个源的搜索结果与加载状态。
class _SourceResult {
  _Load state = _Load.loading;
  List<MusicInfo> list = const [];
}

/// 歌曲换源面板（iOS sheet）：上方是当前歌曲，中间按源分段列出搜索结果，底部是确认操作。
///
/// * 各源搜索并行发出、先到先显示，不等最慢的源；每个源独立显示加载中、无结果与失败重试。
/// * 与当前歌曲同名同歌手且时长相差不超过 5 秒的结果排在前面，并标「匹配」（见 [MusicToggleSheetState.isMatch]）。
/// * 点行选中（左侧圆形勾选）；行尾播放钮只是试听：插到「稍后播放」队首，若正在播放则立即切过去，不改动任何列表。
/// * 底部操作由调用方提供：我的列表中是「替换」，在线歌单中是「添加到…」与「播放」。
class MusicToggleSheet extends StatefulWidget {
  final List<MusicToggleAction> actions;
  const MusicToggleSheet({super.key, required this.actions});
  @override
  State<MusicToggleSheet> createState() => MusicToggleSheetState();
}

class MusicToggleSheetState extends State<MusicToggleSheet> {
  final _popupKey = GlobalKey<MuseloPopupState>();
  bool _created = false;
  MusicInfo? _current;
  Map<String, _SourceResult> _results = {};
  String _source = '';
  MusicInfo? _picked;
  bool _busy = false;

  /// 搜索批次号，每次打开递增；关闭面板时也递增，使晚到的旧结果作废。
  int _seq = 0;

  /// 以 [musicInfo] 为当前歌曲打开面板，并重新搜索所有源。首次调用时才创建弹层。
  void show(MusicInfo musicInfo) {
    _current = musicInfo;
    _picked = null;
    _busy = false;
    _search();
    if (!_created) {
      setState(() => _created = true);
      requestAnimationFrameWhenMounted(_popupKey, () => _popupKey.currentState?.setVisible(true));
    } else {
      setState(() {});
      _popupKey.currentState?.setVisible(true);
    }
  }

  void hide() => _popupKey.currentState?.setVisible(false);

  /// 搜索所有源；传入 [only] 时只重试该源，沿用当前批次号。
  void _search([String? only]) {
    final current = _current;
    if (current == null) return;
    final seq = only == null ? ++_seq : _seq;
    final tasks = searchMusicEachSource(name: current.name, singer: current.singer, only: only);
    if (only == null) {
      _results = {for (final s in tasks.keys) s: _SourceResult()};
      // 默认停在当前歌曲所在源以外的第一个源：换源通常就是要换到别的平台。
      _source = tasks.keys.firstWhere((s) => s != current.source, orElse: () => tasks.keys.isEmpty ? '' : tasks.keys.first);
    } else {
      _results[only] = _SourceResult();
    }
    tasks.forEach((source, task) {
      task.then((list) {
        if (!mounted || seq != _seq) return;
        setState(() {
          _results[source] = _SourceResult()
            ..state = _Load.done
            ..list = _rank(current, list.map(toNewMusicInfo).toList());
        });
      }, onError: (Object _) {
        if (!mounted || seq != _seq) return;
        setState(() => _results[source] = _SourceResult()..state = _Load.error);
      });
    });
  }

  /// 比较用的归一化：转小写并去掉空白与常见标点（中英文）。
  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s\-_·.,，、&/()（）\[\]【】]'), '');

  /// 把 `mm:ss` / `hh:mm:ss` 时长解析成秒；无法解析返回 null。
  static int? _seconds(String? interval) {
    if (interval == null || interval.isEmpty) return null;
    var total = 0;
    for (final p in interval.split(':')) {
      final n = int.tryParse(p);
      if (n == null) return null;
      total = total * 60 + n;
    }
    return total;
  }

  /// 两首歌是否视为同一首：归一化后歌名、歌手都相同，且时长相差不超过 5 秒（任一方缺时长时不比较时长）。
  static bool isMatch(MusicInfo a, MusicInfo b) {
    if (_norm(a.name) != _norm(b.name) || _norm(a.singer) != _norm(b.singer)) return false;
    final x = _seconds(a.interval), y = _seconds(b.interval);
    return x == null || y == null || (x - y).abs() <= 5;
  }

  /// 匹配的结果排在前面，其余保持源返回的原顺序。
  static List<MusicInfo> _rank(MusicInfo current, List<MusicInfo> list) {
    final matched = <MusicInfo>[], rest = <MusicInfo>[];
    for (final m in list) {
      (isMatch(current, m) ? matched : rest).add(m);
    }
    return [...matched, ...rest];
  }

  /// 试听：插到「稍后播放」队首；当前有歌在播时立即切到下一首（即这首）。
  void _preview(MusicInfo musicInfo) {
    final isPlaying = playerState.playMusicInfoMusicInfo != null;
    addTempPlayList([
      {'listId': ListIds.playLater, 'musicInfo': musicInfo, 'isTop': true},
    ]);
    if (isPlaying) playNext();
  }

  /// 执行底部操作，执行期间禁用按钮；操作返回 true 时关闭面板。
  Future<void> _runAction(MusicToggleAction action) async {
    final picked = _picked;
    if (picked == null || _busy) return;
    setState(() => _busy = true);
    var close = false;
    try {
      close = await action.onPress(picked);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (close) hide();
  }

  // ---------------------------------------------------------------- 视图构建

  static String _shortSourceName(BuildContext context, String nameType, String id) {
    final name = context.t('source_${nameType}_$id');
    // 「酷狗音乐」→「酷狗」：五个分段才放得下，也与系统分段控件的短标签风格一致。
    return name.length > 2 && name.endsWith('音乐') ? name.substring(0, name.length - 2).trimRight() : name;
  }

  Widget _subtitle(MuseloTheme theme, MusicInfo info, {bool showInterval = false}) {
    final album = info.meta['albumName']?.toString() ?? '';
    final parts = [
      if (info.singer.isNotEmpty) info.singer,
      if (album.isNotEmpty) album,
      if (showInterval && (info.interval ?? '').isNotEmpty) info.interval!,
    ];
    return _label(parts.join(' · '), size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme));
  }

  Widget _badge(MuseloTheme theme, String text, {bool tinted = false}) {
    final color = tinted ? IosColors.tint(theme) : IosColors.secondaryLabel(theme);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: scaleSizeW(6), vertical: scaleSizeH(1.5)),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(5)))),
      child: _label(text, size: IosType.ptCaption2, weight: IosType.semibold, color: color),
    );
  }

  Widget _currentCard(BuildContext context, MuseloTheme theme, String nameType, MusicInfo current) {
    return IosSection(
      header: context.t('music_toggle__current'),
      inset: _inset,
      margin: EdgeInsets.only(bottom: scaleSizeH(14)),
      children: [
        IosRowShell(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Flexible(child: _label(current.name, size: IosType.ptBody, weight: IosType.semibold, color: IosColors.label(theme))),
                  SizedBox(width: scaleSizeW(6)),
                  _badge(theme, _shortSourceName(context, nameType, current.source)),
                ]),
                SizedBox(height: scaleSizeH(2)),
                _subtitle(theme, current),
              ]),
            ),
            if ((current.interval ?? '').isNotEmpty) ...[
              SizedBox(width: scaleSizeW(8)),
              MuseloText(current.interval!, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme),
                  style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ]),
        ),
      ],
    );
  }

  Widget _selectCircle(MuseloTheme theme, bool selected) {
    final size = scaleSizeW(22);
    return AnimatedContainer(
      duration: MuseloMotion.of(context, MuseloMotion.fast),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? theme.tokens.accentSolid : MuseloColors.transparent,
        border: selected ? null : Border.all(color: IosColors.tertiaryLabel(theme), width: scaleSizeW(1.5)),
      ),
      child: selected ? IosCheckmark(color: theme.tokens.onAccent, size: size * 0.55, strokeWidth: scaleSizeW(2)) : null,
    );
  }

  Widget _resultRow(BuildContext context, MuseloTheme theme, MusicInfo current, MusicInfo info) {
    final selected = identical(_picked, info);
    final isSame = info.id == current.id;
    return IosRow(
      title: info.name,
      leading: _selectCircle(theme, selected),
      onTap: isSame
          ? null
          : () {
              IosHaptics.selection();
              setState(() => _picked = selected ? null : info);
            },
      disabled: isSame,
      content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Flexible(child: _label(info.name, size: IosType.ptBody, color: IosColors.label(theme))),
          if (isSame) ...[
            SizedBox(width: scaleSizeW(6)),
            _badge(theme, context.t('music_toggle__in_use')),
          ] else if (isMatch(current, info)) ...[
            SizedBox(width: scaleSizeW(6)),
            _badge(theme, context.t('music_toggle__match'), tinted: true),
          ],
        ]),
        SizedBox(height: scaleSizeH(2)),
        _subtitle(theme, info, showInterval: true),
      ]),
      trailing: Semantics(
        button: true,
        label: context.t('music_toggle__preview'),
        excludeSemantics: true,
        child: MuseloTouchableOpacity(
          activeOpacity: 0.5,
          onPress: () => _preview(info),
          child: SizedBox.square(
            dimension: IosMetrics.touchTarget,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(color: IosColors.tint(theme).withValues(alpha: 0.12), shape: BoxShape.circle),
                child: SizedBox.square(
                  dimension: scaleSizeW(30),
                  child: Center(child: MuseloIcon('play', color: IosColors.tint(theme), size: 12)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _placeholder(MuseloTheme theme, Widget child) => Padding(
        padding: EdgeInsets.symmetric(vertical: scaleSizeH(36), horizontal: _inset),
        child: Center(child: child),
      );

  Widget _resultList(BuildContext context, MuseloTheme theme, MusicInfo current) {
    final r = _results[_source];
    if (r == null || r.state == _Load.loading) {
      return _placeholder(theme, CupertinoActivityIndicator(radius: scaleSizeW(10), color: IosColors.secondaryLabel(theme)));
    }
    if (r.state == _Load.error) {
      return _placeholder(
        theme,
        MuseloTouchableOpacity(
          activeOpacity: 0.5,
          onPress: () => setState(() => _search(_source)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            MuseloText(context.t('music_toggle__error'), size: IosType.ptBody, color: IosColors.secondaryLabel(theme)),
            SizedBox(height: scaleSizeH(6)),
            MuseloText(context.t('music_toggle__retry'), size: IosType.ptBody, fontWeight: IosType.semibold, color: IosColors.tint(theme)),
          ]),
        ),
      );
    }
    if (r.list.isEmpty) {
      return _placeholder(theme, MuseloText(context.t('music_toggle__empty'), size: IosType.ptBody, color: IosColors.secondaryLabel(theme)));
    }
    return IosSection(
      inset: _inset,
      margin: EdgeInsets.only(bottom: scaleSizeH(8)),
      children: [for (final info in r.list) _resultRow(context, theme, current, info)],
    );
  }

  Widget _actionBar(BuildContext context, MuseloTheme theme) {
    final enabled = _picked != null && !_busy;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(_inset, scaleSizeH(8), _inset, scaleSizeH(4)),
      child: Row(children: [
        for (var i = 0; i < widget.actions.length; i++) ...[
          if (i > 0) SizedBox(width: scaleSizeW(10)),
          Expanded(child: _actionButton(theme, widget.actions[i], enabled)),
        ],
      ]),
    );
  }

  Widget _actionButton(MuseloTheme theme, MusicToggleAction action, bool enabled) {
    final bg = action.primary ? theme.tokens.accentSolid : IosColors.tint(theme).withValues(alpha: 0.14);
    final fg = action.primary ? theme.tokens.onAccent : IosColors.tint(theme);
    return Semantics(
      button: true,
      enabled: enabled,
      excludeSemantics: true,
      label: action.label,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.7,
        disabled: !enabled,
        onPress: () => _runAction(action),
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.4,
          duration: MuseloMotion.of(context, MuseloMotion.fast),
          child: Container(
            height: scaleSizeH(50),
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md),
            decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
            child: MuseloText(action.label, size: IosType.ptBody, fontWeight: IosType.semibold, color: fg, numberOfLines: 1),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_created) return const SizedBox.shrink();
    final current = _current;
    final theme = context.theme;
    return MuseloPopup(
      key: _popupKey,
      title: context.t('toggle_source'),
      maxWidth: scaleSizeW(600),
      tintAmount: IosCard.tintAmount,
      onHide: () => _seq++,
      child: current == null
          ? const SizedBox.shrink()
          : SourceNameTypeBuilder(
              builder: (context, nameType) => _withDetents(Column(
                // 手机上高度由 IosSheetDetents 决定（中 / 大两档），列表填满、操作栏贴底；
                // PC 居中面板没有档位，仍按内容高度布局。
                mainAxisSize: isDesktopPlatform ? MainAxisSize.min : MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    fit: isDesktopPlatform ? FlexFit.loose : FlexFit.tight,
                    child: SingleChildScrollView(
                      padding: EdgeInsets.only(top: scaleSizeH(4)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _currentCard(context, theme, nameType, current),
                          if (_results.isNotEmpty)
                            Padding(
                              padding: EdgeInsetsDirectional.fromSTEB(_inset, 0, _inset, scaleSizeH(12)),
                              child: GlassSegmented<String>(
                                values: _results.keys.toList(),
                                selected: _source,
                                expand: true,
                                height: 32,
                                labelOf: (s) => _shortSourceName(context, nameType, s),
                                onChanged: (s) {
                                  if (s == _source) return;
                                  setState(() => _source = s);
                                },
                              ),
                            ),
                          _resultList(context, theme, current),
                        ],
                      ),
                    ),
                  ),
                  _actionBar(context, theme),
                ],
              )),
            ),
    );
  }
}

/// 换源结果可能很长（五个源、每源几十条）：手机上像系统 sheet 一样先停在中档（屏高 55%），
/// 拖 grabber / 标题栏向上展开到大档，中档再向下拖则关闭。PC 是居中面板，不分档。
Widget _withDetents(Widget child) => isDesktopPlatform ? child : IosSheetDetents(medium: 0.55, child: child);

/// 面板内容的左右内缩。
double get _inset => scaleSizeW(12);

/// 面板中的单行短标签。刻意使用 Flutter 的 Text 而非原生文本视图：后者异步测量宽度，
/// 与徽标同排时会被提前截断成「七里…」。
Widget _label(String text, {required double size, required Color color, FontWeight? weight}) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      softWrap: false,
      style: TextStyle(fontSize: setSpText(size), color: color, fontWeight: weight),
    );
