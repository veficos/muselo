import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../../components/common/button.dart';
import '../../../../../../components/common/text.dart';
import '../../../../../../components/glass/glass_segmented.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../config/constant.dart' show ComponentIds;
import '../../../../../../core/theme.dart' as core_theme;
import '../../../../../../core/theme_engine/registry.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../store/common/state.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../store/theme/state.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/themes/index.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/tools.dart';
import '../../../../../theme_config/preview.dart';

enum _Mode { light, dark, auto }

_Mode _currentMode() => switch (appearanceMode()) {
  'auto' when getIsSupportedAutoTheme() => _Mode.auto,
  'dark' => _Mode.dark,
  _ => _Mode.light,
};

String? get _homeId => commonState.componentIds[ComponentIds.home];

/// 外观模式：浅色 / 深色 / 自动（iOS「显示与亮度」样式的三张卡片）。
class AppearanceMode extends StatefulWidget {
  const AppearanceMode({super.key});
  @override
  State<AppearanceMode> createState() => _AppearanceModeState();
}

class _AppearanceModeState extends State<AppearanceMode> with SettingWatcher {
  final _supportsAuto = getIsSupportedAutoTheme();

  @override
  List<String> get watchSettingKeys => const ['theme.mode'];

  void _choose(_Mode mode, _Mode current) {
    if (mode == current) return;
    IosHaptics.selection();
    core_theme.setAppearanceMode(mode.name);
  }

  @override
  Widget build(BuildContext context) {
    final current = _currentMode();
    return IosSection(
      header: context.t('appearance_mode'),
      footer: _supportsAuto ? context.t('appearance_auto_tip') : null,
      children: [
        IosRowShell(
          padding: EdgeInsets.symmetric(horizontal: IosMetrics.rowInset, vertical: scaleSizeH(16)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final m in [_Mode.light, _Mode.dark, if (_supportsAuto) _Mode.auto])
                _ModeCard(
                  mode: m,
                  label: context.t(switch (m) {
                    _Mode.light => 'appearance_light',
                    _Mode.dark => 'appearance_dark',
                    _Mode.auto => 'appearance_auto',
                  }),
                  active: current == m,
                  onPress: () => _choose(m, current),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 一张外观卡片：界面缩略图 + 名称 + 圆形勾选（iOS「显示与亮度」的样式）。
class _ModeCard extends StatelessWidget {
  final _Mode mode;
  final String label;
  final bool active;
  final VoidCallback onPress;
  const _ModeCard({required this.mode, required this.label, required this.active, required this.onPress});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final w = scaleSizeW(70);
    final h = w * 1.55;
    final radius = BorderRadius.circular(w * 0.18);
    // 有槽位主题的渲染结果时画真实主题，否则退回通用的系统配色缩略图。
    Widget mock(bool dark) {
      final preview = slotRenderPreview(dark);
      return preview != null
          ? ThemePreview(result: preview, width: w, radius: BorderRadius.zero)
          : _MockScreen(dark: dark, accent: theme.tokens.accentSolid);
    }
    final face = ClipRSuperellipse(
      borderRadius: radius,
      child: SizedBox(
        width: w,
        height: h,
        child: switch (mode) {
          _Mode.light => mock(false),
          _Mode.dark => mock(true),
          _Mode.auto => Stack(
            children: [
              Positioned.fill(child: mock(false)),
              Positioned.fill(
                child: ClipRect(clipper: const _RightHalf(), child: mock(true)),
              ),
            ],
          ),
        },
      ),
    );
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.7,
        onPress: onPress,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(
                  borderRadius: radius,
                  side: BorderSide(color: theme.tokens.separator, width: 0.5),
                ),
                shadows: [BoxShadow(color: theme.tokens.shadow, blurRadius: 6, offset: const Offset(0, 2))],
              ),
              child: face,
            ),
            SizedBox(height: scaleSizeH(8)),
            MuseloText(label, size: IosType.ptSubhead, color: IosColors.label(theme), fontWeight: active ? MuseloType.semibold : null),
            SizedBox(height: scaleSizeH(6)),
            _RadioMark(active: active),
          ],
        ),
      ),
    );
  }
}

class _RightHalf extends CustomClipper<Rect> {
  const _RightHalf();
  @override
  Rect getClip(Size size) => Rect.fromLTRB(size.width / 2, 0, size.width, size.height);
  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}

/// 缩略界面：状态栏、标题条、几行列表、底部胶囊。
class _MockScreen extends StatelessWidget {
  final bool dark;
  final Color accent;
  const _MockScreen({required this.dark, required this.accent});

  @override
  Widget build(BuildContext context) {
    final bg = dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
    final card = dark ? const Color(0xFF2C2C2E) : const Color(0xFFFFFFFF);
    final line = dark ? const Color(0xFF48484A) : const Color(0xFFD1D1D6);
    Widget bar(double widthFactor, Color c, double height) => FractionallySizedBox(
      widthFactor: widthFactor,
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        height: height,
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(height / 2)),
      ),
    );
    return LayoutBuilder(
      builder: (context, c) {
        final u = c.maxWidth / 70;
        return Container(
          color: bg,
          padding: EdgeInsetsDirectional.fromSTEB(7 * u, 10 * u, 7 * u, 7 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bar(0.55, dark ? const Color(0xFFE5E5EA) : const Color(0xFF3A3A3C), 5 * u),
              SizedBox(height: 7 * u),
              Container(
                padding: EdgeInsets.all(5 * u),
                decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(5 * u)),
                child: Column(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) SizedBox(height: 5 * u),
                      Row(
                        children: [
                          Container(
                            width: 7 * u,
                            height: 7 * u,
                            decoration: BoxDecoration(color: i == 0 ? accent : line, borderRadius: BorderRadius.circular(2 * u)),
                          ),
                          SizedBox(width: 4 * u),
                          Expanded(child: bar(i == 1 ? 0.6 : 0.85, line, 3 * u)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const Spacer(),
              Center(
                child: Container(
                  width: 34 * u,
                  height: 8 * u,
                  decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(4 * u)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// iOS 圆形勾选：选中为主色实心圆 + 白勾，未选中为灰色空心圆。
class _RadioMark extends StatelessWidget {
  final bool active;
  const _RadioMark({required this.active});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final d = scaleSizeW(22);
    return AnimatedContainer(
      duration: MuseloMotion.of(context, MuseloMotion.control),
      width: d,
      height: d,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? theme.tokens.accentSolid : MuseloColors.transparent,
        border: active ? null : Border.all(color: IosColors.tertiaryLabel(theme), width: 1.5),
      ),
      child: active ? Icon(CupertinoIcons.checkmark_alt, size: scaleSizeW(15), color: theme.tokens.onAccent) : null,
    );
  }
}

/// 主题选择：列出适用于当前一侧（浅色或深色）的全部主题脚本，带实时渲染的缩略图。
/// 自动模式下可切换正在设置的是浅色还是深色一侧。
class ThemePicker extends StatefulWidget {
  const ThemePicker({super.key});
  @override
  State<ThemePicker> createState() => _ThemePickerState();
}

class _ThemePickerState extends State<ThemePicker> with SettingWatcher {
  List<ThemeEntry>? _entries;
  bool? _loadedSide;
  bool? _autoSide;
  int _loadSeq = 0;

  @override
  List<String> get watchSettingKeys => const ['theme.mode', 'theme.lightId', 'theme.darkId', 'theme.hideBgDark'];

  @override
  void initState() {
    super.initState();
    themeRegistryRevision.addListener(_reload);
    _load();
  }

  @override
  void dispose() {
    themeRegistryRevision.removeListener(_reload);
    super.dispose();
  }

  bool get _side => switch (_currentMode()) {
    _Mode.auto => _autoSide ?? themeState.shouldUseDarkColors,
    _Mode.dark => true,
    _Mode.light => false,
  };

  void _reload() => _load(force: true);

  Future<void> _load({bool force = false}) async {
    final side = _side;
    if (!force && _loadedSide == side && _entries != null) return;
    final seq = ++_loadSeq;
    _loadedSide = side;
    final entries = await loadThemeEntries(dark: side);
    if (!mounted || seq != _loadSeq) return;
    setState(() => _entries = entries);
  }

  void _pick(ThemeEntry e, bool side, bool active) {
    if (e.error != null) {
      toast(context.t('theme_broken_tip', {'message': e.error!.split('\n').first}), 'long');
      return;
    }
    if (active) return;
    IosHaptics.selection();
    core_theme.selectTheme(e.script.id, dark: side);
  }

  @override
  Widget build(BuildContext context) {
    final side = _side;
    if (_loadedSide != side) unawaited(_load());
    final mode = _currentMode();
    final selectedId = slotThemeId(side);
    final entries = _entries;
    final selectedScript = findThemeScript(selectedId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (mode == _Mode.auto)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, 0, IosMetrics.groupInset, MuseloSpace.md),
            child: GlassSegmented<bool>(
              values: const [false, true],
              selected: side,
              expand: true,
              height: 32,
              labelOf: (dark) => context.t(dark ? 'appearance_slot_dark' : 'appearance_slot_light'),
              onChanged: (dark) => setState(() => _autoSide = dark),
            ),
          ),
        IosSection(
          header: context.t(side ? 'appearance_themes_dark' : 'appearance_themes_light'),
          footer: context.t('appearance_theme_tip'),
          children: [
            IosRowShell(
              padding: EdgeInsets.symmetric(horizontal: scaleSizeW(6), vertical: scaleSizeH(14)),
              child: entries == null
                  ? SizedBox(
                      height: scaleSizeH(120),
                      child: Center(child: CupertinoActivityIndicator(radius: scaleSizeW(9), color: context.theme.tokens.labelSecondary)),
                    )
                  : LayoutBuilder(
                      builder: (context, c) {
                        final cols = (c.maxWidth / scaleSizeW(96)).floor().clamp(3, 7);
                        final w = c.maxWidth / cols;
                        return Wrap(
                          runSpacing: scaleSizeH(14),
                          children: [
                            for (final e in entries)
                              SizedBox(
                                width: w,
                                child: _ThemeTile(
                                  key: ValueKey(e.script.id),
                                  entry: e,
                                  width: w - scaleSizeW(22),
                                  active: e.script.id == selectedId,
                                  onPress: () => _pick(e, side, e.script.id == selectedId),
                                  onSettings: e.descriptor == null ? null : () => navigations.pushThemeConfigScreen(_homeId, e.script.id, side),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
        IosSection(
          children: [
            IosRow(
              title: context.t('appearance_theme_settings'),
              value: selectedScript?.name ?? '',
              chevron: true,
              leading: const IosIconTile(CupertinoIcons.slider_horizontal_3),
              disabled: selectedScript == null,
              onTap: () => navigations.pushThemeConfigScreen(_homeId, selectedId, side),
            ),
            IosRow(
              title: context.t('appearance_theme_manage'),
              value: importedThemeScripts.isEmpty ? null : '${importedThemeScripts.length}',
              chevron: true,
              leading: const IosIconTile(CupertinoIcons.square_stack_3d_up_fill),
              onTap: () => navigations.pushThemeManageScreen(_homeId),
            ),
          ],
        ),
      ],
    );
  }
}

/// 一个主题：缩略图 + 名称；选中时外圈描边并在角上打勾，导入的主题名称前带标记。
/// 长按弹出带缩略图预览的上下文菜单：〔使用此主题〕〔主题设置〕。
class _ThemeTile extends StatelessWidget {
  final ThemeEntry entry;
  final double width;
  final bool active;
  final VoidCallback onPress;

  /// 打开该主题的设置；为 null 时（主题脚本无效）不提供菜单。
  final VoidCallback? onSettings;
  const _ThemeTile({super.key, required this.entry, required this.width, required this.active, required this.onPress, this.onSettings});

  Future<void> _showMenu(BuildContext context, Widget face) async {
    final rect = iosMenuAnchorOf(context);
    final id = await showIosContextMenu<String>(
      context: context,
      anchor: rect,
      preview: face,
      sections: [
        IosMenuSection([
          IosMenuItem('use', context.t('appearance_theme_use'), icon: CupertinoIcons.checkmark_circle, disabled: active),
          IosMenuItem('settings', context.t('appearance_theme_settings'), icon: CupertinoIcons.slider_horizontal_3),
        ]),
      ],
    );
    switch (id) {
      case 'use':
        onPress();
      case 'settings':
        onSettings?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final ring = scaleSizeW(2.5);
    final gap = scaleSizeW(2);
    final radius = width * 0.16;
    final preview = entry.preview;
    final h = width * 1.55;
    final Widget face = preview != null
        ? ThemePreview(result: preview, width: width, radius: BorderRadius.circular(radius))
        : Container(
            width: width,
            height: h,
            decoration: ShapeDecoration(
              color: theme.tokens.fill,
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius)),
            ),
            child: Icon(CupertinoIcons.exclamationmark_triangle, size: scaleSizeW(22), color: theme.tokens.warning),
          );
    return Semantics(
      button: true,
      selected: active,
      label: entry.script.name,
      excludeSemantics: true,
      child: GestureDetector(
        onLongPress: onSettings == null ? null : () => _showMenu(context, face),
        child: MuseloTouchableOpacity(
          activeOpacity: 0.7,
          onPress: onPress,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: MuseloMotion.of(context, MuseloMotion.control),
                padding: EdgeInsets.all(ring + gap),
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(radius + ring + gap),
                    side: BorderSide(color: active ? theme.tokens.accentSolid : MuseloColors.transparent, width: ring),
                  ),
                ),
                child: Stack(
                  children: [
                    DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: ShapeDecoration(
                        shape: RoundedSuperellipseBorder(
                          borderRadius: BorderRadius.circular(radius),
                          side: BorderSide(color: theme.tokens.separator, width: 0.5),
                        ),
                      ),
                      child: face,
                    ),
                    if (active)
                      Positioned(
                        right: scaleSizeW(5),
                        bottom: scaleSizeW(5),
                        child: Container(
                          width: scaleSizeW(20),
                          height: scaleSizeW(20),
                          decoration: BoxDecoration(
                            color: theme.tokens.accentSolid,
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFFFFFFFF), width: scaleSizeW(1.5)),
                          ),
                          child: Icon(CupertinoIcons.checkmark_alt, size: scaleSizeW(13), color: theme.tokens.onAccent),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(height: scaleSizeH(5)),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: scaleSizeW(2)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (!entry.script.builtin) ...[
                      Icon(CupertinoIcons.cube_box_fill, size: scaleSizeW(11), color: theme.tokens.labelTertiary),
                      SizedBox(width: scaleSizeW(2)),
                    ],
                    Flexible(
                      child: MuseloText(
                        entry.script.name,
                        size: MuseloType.ptCaption,
                        color: active ? theme.tokens.accent : theme.tokens.labelSecondary,
                        fontWeight: active ? MuseloType.semibold : null,
                        numberOfLines: 1,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
