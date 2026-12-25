import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../../components/common/choose_path/index.dart' show selectFile;
import '../../components/common/image_background.dart';
import '../../components/common/slider.dart';
import '../../components/common/text.dart';
import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_color_picker.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_states.dart';
import '../../components/ios/ios_text_prompt.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/page_content.dart';
import '../../core/theme.dart' as core_theme;
import '../../core/theme_engine/registry.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../store/setting/hook.dart';
import '../../theme/color_parser.dart';
import '../../theme/theme.dart';
import '../../theme/themes/index.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/fs.dart' as fs;
import '../../utils/log.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import '../source_manage/theme_actions.dart' show checkThemeUpdate, confirmRemoveTheme;
import 'preview.dart';
import '../../components/ios/ios_prominent_button.dart';

/// 主题设置页：按主题脚本声明的选项（颜色、开关、选择、滑杆、文本、图片）生成设置界面，改动实时重绘预览缩略图；
/// 该主题正被 [dark] 对应的槽位使用且当前外观一致时，同时刷新整个应用的主题。
/// 页面还提供重置、查看脚本源码，以及导入主题的检查更新与删除。
class ThemeConfig extends StatefulWidget {
  final String componentId;
  final String themeId;

  /// 配置并渲染深色一侧（主题同时支持浅色与深色时才有区别）。
  final bool dark;
  const ThemeConfig({super.key, required this.componentId, required this.themeId, required this.dark});

  @override
  State<ThemeConfig> createState() => _ThemeConfigState();
}

class _ThemeConfigState extends State<ThemeConfig> with SettingWatcher {
  ThemeScript? _script;
  ThemeDescriptor? _descriptor;
  Map<String, dynamic> _values = {};
  Map<String, dynamic>? _preview;
  String? _error;
  bool _loading = true;

  /// 滑杆拖动中的临时值，松手才提交。
  final Map<String, double> _dragging = {};

  /// 渲染序号；较早发起但较晚完成的渲染结果直接丢弃。
  int _renderSeq = 0;

  @override
  // 槽位或外观模式变化会影响「使用中」状态，需要重建。
  List<String> get watchSettingKeys => const ['theme.lightId', 'theme.darkId', 'theme.mode'];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await initThemeRegistry();
    final s = findThemeScript(widget.themeId);
    if (s == null) {
      setState(() {
        _loading = false;
        _error = i18n.t('theme_not_found');
      });
      return;
    }
    final d = await describeTheme(s);
    if (!mounted) return;
    _script = s;
    _descriptor = d;
    _values = {...?d?.defaults, ...themeOptionValues(s.id)};
    if (d == null) {
      setState(() {
        _loading = false;
        _error = themeDescribeError(s) ?? 'Unknown error';
      });
      return;
    }
    await _render();
    if (mounted) setState(() => _loading = false);
  }

  void _pop() => navigations.pop(widget.componentId);

  bool get _inUse => slotThemeId(widget.dark) == widget.themeId;

  bool get _customized => themeOptionValues(widget.themeId).isNotEmpty;

  Future<void> _render() async {
    final s = _script;
    if (s == null) return;
    final seq = ++_renderSeq;
    try {
      final r = await renderTheme(s, dark: widget.dark, options: _values);
      if (!mounted || seq != _renderSeq) return;
      setState(() {
        _preview = r;
        _error = null;
      });
    } catch (e) {
      if (!mounted || seq != _renderSeq) return;
      setState(() => _error = e.toString());
    }
  }

  /// 修改一个选项：只持久化与默认值不同的选项，然后重绘预览；该主题正在当前外观下使用时刷新应用主题。
  Future<void> _commit(String key, Object? value) async {
    final d = _descriptor;
    final s = _script;
    if (d == null || s == null) return;
    setState(() => _values = {..._values, key: value});
    final defaults = d.defaults;
    final stored = {
      for (final e in _values.entries)
        if (defaults.containsKey(e.key) && defaults[e.key] != e.value) e.key: e.value,
    };
    await setThemeOptionValues(s.id, stored);
    await _render();
    if (_inUse && isEffectiveDark() == widget.dark) unawaited(core_theme.refreshTheme());
  }

  Future<void> _reset() async {
    final s = _script;
    final d = _descriptor;
    if (s == null || d == null) return;
    final r = await showIosAlert(
      context: context,
      title: context.t('theme_reset_title'),
      message: context.t('theme_reset_message'),
      actions: [
        IosAlertAction(context.t('cancel'), cancel: true),
        IosAlertAction(context.t('theme_reset_confirm'), destructive: true),
      ],
    );
    if (r != 1 || !mounted) return;
    setState(() => _values = d.defaults);
    await setThemeOptionValues(s.id, const {});
    await _render();
    if (_inUse && isEffectiveDark() == widget.dark) unawaited(core_theme.refreshTheme());
  }

  void _use() {
    IosHaptics.selection();
    core_theme.selectTheme(widget.themeId, dark: widget.dark);
  }

  // ------------------------------------------------------------ 各类选项的编辑器

  Future<void> _editColor(Map<String, dynamic> o) async {
    final current = parseColor(_values[o['key']]?.toString());
    final hex = await showIosColorPicker(context: context, title: localizedText(o['label']), initial: current);
    if (hex != null) await _commit(o['key'] as String, hex);
  }

  Future<void> _editSelect(Map<String, dynamic> o) async {
    final items = (o['items'] as List).cast<Map>();
    final r = await showIosActionSheet(
      context: context,
      title: localizedText(o['label']),
      actions: [
        for (final it in items) IosAlertAction(localizedText(it['label'])),
        IosAlertAction(context.t('cancel'), cancel: true),
      ],
    );
    if (r == null || r < 0 || r >= items.length) return;
    IosHaptics.selection();
    await _commit(o['key'] as String, items[r]['value'].toString());
  }

  Future<void> _editText(Map<String, dynamic> o) async {
    final text = await showIosTextPrompt(
      context: context,
      title: localizedText(o['label']),
      message: localizedText(o['description']),
      initialText: _values[o['key']]?.toString() ?? '',
      placeholder: localizedText(o['placeholder']),
      maxLength: (o['maxLength'] as num?)?.toInt(),
    );
    if (text != null) await _commit(o['key'] as String, text);
  }

  Future<void> _editImage(Map<String, dynamic> o) async {
    final key = o['key'] as String;
    final has = (_values[key]?.toString() ?? '').isNotEmpty;
    final r = await showIosActionSheet(
      context: context,
      title: localizedText(o['label']),
      actions: [
        IosAlertAction(context.t('theme_image_choose')),
        if (has) IosAlertAction(context.t('theme_image_remove'), destructive: true),
        IosAlertAction(context.t('cancel'), cancel: true),
      ],
    );
    if (r == 0) {
      final dir = themeImageDir;
      await Directory(dir).create(recursive: true);
      final picked = await selectFile(extTypes: const ['jpg', 'jpeg', 'png', 'webp'], toPath: dir);
      if (picked == null) return;
      // 复制进来的文件保留原名，改成「主题_选项_时间戳」的唯一名称，避免不同主题或多次选择互相覆盖。
      final ext = p.extension(picked).toLowerCase();
      final name = '${widget.themeId}_${key}_${DateTime.now().millisecondsSinceEpoch}$ext';
      try {
        await fs.rename(picked, name);
      } catch (e) {
        // 图片保存失败：界面弹出说明，原始错误只写日志。
        log.error('theme image save failed: $e');
        if (mounted) await showFailureAlert(i18n.t('theme_image_failed'), message: i18n.t('theme_image_failed_tip'), context: context);
        return;
      }
      _deleteImage(_values[key]?.toString());
      await _commit(key, 'file:$name');
    } else if (has && r == 1) {
      _deleteImage(_values[key]?.toString());
      await _commit(key, '');
    }
  }

  // 只删除本主题自己保存的图片文件（file:<themeId>_ 前缀），其他引用不动。
  void _deleteImage(String? ref) {
    if (ref == null || !ref.startsWith('file:${widget.themeId}_')) return;
    final path = resolveThemeImage(ref);
    if (path != null) File(path).delete().catchError((_) => File(path));
  }

  // ------------------------------------------------------------ 界面

  @override
  Widget build(BuildContext context) {
    final s = _script;
    return PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IosNavBar(
            title: s?.name ?? '',
            onBack: _pop,
            trailing: _customized && _descriptor != null ? IosBarTextButton(context.t('theme_reset'), onPress: _reset) : null,
          ),
          Expanded(
            child: _loading
                ? const IosLoadingView()
                : ListView(
                    padding: EdgeInsets.only(top: scaleSizeH(4), bottom: scaleSizeH(40)),
                    children: [
                      if (s != null) _header(context, s),
                      if (_error != null) _errorSection(context),
                      ..._optionSections(context),
                      if (s != null) _scriptSection(context, s),
                      if (s != null && !s.builtin) _importedSection(context, s),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, ThemeScript s) {
    final theme = context.theme;
    final meta = s.meta;
    final info = [
      if ((meta.version ?? '').isNotEmpty) 'v${meta.version}',
      if ((meta.author ?? '').isNotEmpty) meta.author!,
      context.t(widget.dark ? 'appearance_dark' : 'appearance_light'),
    ].join(' · ');
    final preview = _preview;
    final w = scaleSizeW(120);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset + MuseloSpace.lg, MuseloSpace.sm, IosMetrics.groupInset + MuseloSpace.lg, MuseloSpace.xl),
      child: Column(
        children: [
          Container(
            decoration: ShapeDecoration(
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(w * 0.16),
                side: BorderSide(color: theme.tokens.separator, width: 0.5),
              ),
              shadows: [BoxShadow(color: theme.tokens.shadow, blurRadius: 18, offset: const Offset(0, 6))],
            ),
            child: preview == null
                ? SizedBox(width: w, height: w * 1.55)
                : ThemePreview(result: preview, width: w),
          ),
          SizedBox(height: MuseloSpace.lg),
          MuseloText(s.name, size: IosType.ptTitle2, fontWeight: IosType.bold, color: IosColors.label(theme), textAlign: TextAlign.center),
          SizedBox(height: scaleSizeH(4)),
          MuseloText(info, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme), textAlign: TextAlign.center),
          if (meta.description.isNotEmpty) ...[
            SizedBox(height: scaleSizeH(6)),
            MuseloText(meta.description, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme), textAlign: TextAlign.center),
          ],
          SizedBox(height: MuseloSpace.md),
          if (_inUse)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(CupertinoIcons.checkmark_seal_fill, size: scaleSizeW(16), color: theme.tokens.success),
              SizedBox(width: scaleSizeW(4)),
              MuseloText(context.t('theme_in_use'), size: IosType.ptFootnote, fontWeight: IosType.semibold, color: theme.tokens.success),
            ])
          else if (_descriptor != null && _error == null)
            IosProminentButton(context.t('theme_use'), onPress: _use, height: 36, expand: false),
        ],
      ),
    );
  }

  Widget _errorSection(BuildContext context) {
    return IosSection(
      header: context.t('theme_error'),
      children: [
        IosRowShell(
          child: MuseloText(_error!, size: IosType.ptFootnote, color: context.theme.tokens.destructive, selectable: true),
        ),
      ],
    );
  }

  /// 内置分组名使用本地化标题，脚本自定义的分组名按多语言文本解析。
  String _sectionTitle(BuildContext context, Object? section) => switch (section) {
    null || 'general' => context.t('theme_section_general'),
    'color' => context.t('theme_section_color'),
    'background' => context.t('theme_section_background'),
    'typography' => context.t('theme_section_typography'),
    'buttons' => context.t('theme_section_buttons'),
    'shape' => context.t('theme_section_shape'),
    'glass' => context.t('theme_section_glass'),
    'motion' => context.t('theme_section_motion'),
    'controls' => context.t('theme_section_controls'),
    'player' => context.t('theme_section_player'),
    _ => localizedText(section),
  };

  List<Widget> _optionSections(BuildContext context) {
    final d = _descriptor;
    if (d == null) return const [];
    if (d.options.isEmpty) {
      return [
        IosSection(footer: context.t('theme_no_options'), children: const []),
      ];
    }
    // 按 section 分组，分组顺序为各 section 首次出现的顺序。
    final groups = <String, List<Map<String, dynamic>>>{};
    final titles = <String, Object?>{};
    for (final o in d.options) {
      final key = o['section'] is String ? o['section'] as String : (o['section'] == null ? '' : o['section'].toString());
      groups.putIfAbsent(key, () => []).add(o);
      titles[key] = o['section'];
    }
    return [
      for (final e in groups.entries)
        IosSection(
          header: _sectionTitle(context, titles[e.key]),
          children: [
            IosRowDivided(children: [for (final o in e.value) _optionRow(context, o)]),
          ],
        ),
    ];
  }

  Widget _optionRow(BuildContext context, Map<String, dynamic> o) {
    final theme = context.theme;
    final key = o['key'] as String;
    final label = localizedText(o['label']);
    final desc = localizedText(o['description']);
    final value = _values[key];
    switch (o['type']) {
      case 'color':
        final c = parseColor(value?.toString());
        return IosRow(
          title: label,
          subtitle: desc.isEmpty ? null : desc,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            MuseloText(colorToHex(c).toUpperCase(), size: IosType.ptSubhead, color: IosColors.secondaryLabel(theme)),
            SizedBox(width: MuseloSpace.sm),
            Container(
              width: scaleSizeW(26),
              height: scaleSizeW(26),
              decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: theme.tokens.separator, width: 0.5)),
            ),
          ]),
          onTap: () => _editColor(o),
        );
      case 'switch':
        return IosSwitchRow(
          title: label,
          subtitle: desc.isEmpty ? null : desc,
          value: value == true,
          onChanged: (v) => _commit(key, v),
        );
      case 'select':
        final items = (o['items'] as List).cast<Map>();
        final item = items.where((it) => it['value'] == value).firstOrNull;
        return IosRow(
          title: label,
          subtitle: desc.isEmpty ? null : desc,
          value: item == null ? '' : localizedText(item['label']),
          chevron: true,
          onTap: () => _editSelect(o),
        );
      case 'slider':
        final min = (o['min'] as num).toDouble();
        final max = (o['max'] as num).toDouble();
        final step = (o['step'] as num?)?.toDouble();
        final v = _dragging[key] ?? (value as num?)?.toDouble() ?? min;
        return IosRowShell(
          padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.rowInset, scaleSizeH(10), IosMetrics.rowInset, scaleSizeH(2)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(child: MuseloText(label, size: IosType.ptBody, color: IosColors.label(theme))),
                MuseloText(_formatSlider(o, v), size: IosType.ptBody, color: IosColors.secondaryLabel(theme)),
              ]),
              if (desc.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: scaleSizeH(2)),
                  child: MuseloText(desc, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
                ),
              MuseloSlider(
                value: v,
                minimumValue: min,
                maximumValue: max,
                step: step,
                onValueChange: (nv) => setState(() => _dragging[key] = nv),
                onSlidingComplete: (nv) {
                  _dragging.remove(key);
                  _commit(key, _snap(nv, min, step));
                },
              ),
            ],
          ),
        );
      case 'text':
        final t = value?.toString() ?? '';
        return IosRow(
          title: label,
          subtitle: desc.isEmpty ? null : desc,
          value: t.isEmpty ? context.t('theme_value_empty') : t,
          chevron: true,
          onTap: () => _editText(o),
        );
      case 'image':
        final path = resolveThemeImage(value?.toString());
        return IosRow(
          title: label,
          subtitle: desc.isEmpty ? null : desc,
          value: path == null ? context.t('theme_value_empty') : null,
          trailing: path == null
              ? null
              : ClipRRect(
                  borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(6))),
                  child: MuseloImageBackground(source: path, width: scaleSizeW(30), height: scaleSizeW(40), backgroundColor: theme.tokens.fill),
                ),
          chevron: true,
          onTap: () => _editImage(o),
        );
    }
    return const SizedBox.shrink();
  }

  /// 把滑杆值对齐到 min + n × step。
  double _snap(double v, double min, double? step) {
    if (step == null || step <= 0) return v;
    final n = ((v - min) / step).round();
    // 消除浮点误差（如 0.1 + 0.2），按步长的小数位数四舍五入。
    final digits = step.toString().contains('.') ? step.toString().split('.').last.length : 0;
    return double.parse((min + n * step).toStringAsFixed(digits));
  }

  String _formatSlider(Map<String, dynamic> o, double v) {
    if (o['format'] == 'percent') return '${(v * 100).round()}%';
    final step = (o['step'] as num?)?.toDouble();
    final digits = step == null ? 2 : (step.toString().contains('.') ? step.toString().split('.').last.length : 0);
    return v.toStringAsFixed(digits);
  }

  /// 查看主题脚本源码的入口：内置与导入的主题都提供，脚本出错时也能进入查看。
  Widget _scriptSection(BuildContext context, ThemeScript s) {
    final lines = '\n'.allMatches(s.script).length + 1;
    return IosSection(
      header: context.t('theme_section_script'),
      children: [
        IosRow(
          title: context.t('theme_view_script'),
          value: context.t('theme_script_summary', {'lines': lines, 'size': _formatBytes(utf8.encode(s.script).length)}),
          leading: const IosIconTile(CupertinoIcons.chevron_left_slash_chevron_right),
          chevron: true,
          onTap: () => navigations.pushThemeScriptViewScreen(widget.componentId, widget.themeId),
        ),
      ],
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  /// 导入主题的来源分组：检查更新（有来源链接时）与删除，删除成功后退出本页。
  Widget _importedSection(BuildContext context, ThemeScript s) {
    return IosSection(
      header: context.t('theme_section_source'),
      footer: s.sourceUrl,
      children: [
        IosRowDivided(children: [
          if (s.sourceUrl != null)
            IosRow(title: context.t('theme_check_update'), tinted: true, onTap: () => checkThemeUpdate(context, s)),
          IosRow(
            title: context.t('theme_remove'),
            destructive: true,
            onTap: () async {
              if (await confirmRemoveTheme(context, s)) _pop();
            },
          ),
        ]),
      ],
    );
  }
}
