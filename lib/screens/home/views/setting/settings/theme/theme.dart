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
import '../../../../../../utils/log.dart';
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

/// 外观覆盖：跟随系统（默认、第一项）/ 始终浅色 / 始终深色。
///
/// 为什么放在页面底部的「高级」里：HIG 不建议应用自带外观开关，默认应跟随系统；
/// 浅色、深色各自选哪套主题才是常用设置（见 [ThemePicker]），强制浅色 / 深色只留给少数需要的人。
/// 设备不支持跟随系统时只列浅色与深色，也不显示「默认跟随系统」的说明。
class AppearanceMode extends StatefulWidget {
  const AppearanceMode({super.key});
  @override
  State<AppearanceMode> createState() => _AppearanceModeState();
}

class _AppearanceModeState extends State<AppearanceMode> with SettingWatcher {
  final _supportsAuto = getIsSupportedAutoTheme();

  @override
  List<String> get watchSettingKeys => const ['theme.mode'];

  @override
  Widget build(BuildContext context) {
    return IosSelectSection<_Mode>(
      header: context.t('appearance_advanced'),
      footer: _supportsAuto ? context.t('appearance_auto_tip') : null,
      values: [if (_supportsAuto) _Mode.auto, _Mode.light, _Mode.dark],
      selected: _currentMode(),
      labelOf: (m) => context.t(switch (m) {
        _Mode.auto => 'appearance_auto',
        _Mode.light => 'appearance_always_light',
        _Mode.dark => 'appearance_always_dark',
      }),
      onChanged: (m) => core_theme.setAppearanceMode(m.name),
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
      // 轻点用不了的主题是用户的直接操作：用警告框说明原因；脚本报错原文只写日志
      log.warn('theme ${e.script.id} is broken: ${e.error}');
      showFailureAlert(context.t('theme_broken_tip'), message: context.t('theme_broken_message'), context: context);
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
              onTap: () => navigations.pushSourceManageScreen(_homeId, 'theme'),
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
