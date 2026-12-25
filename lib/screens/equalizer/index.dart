import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/slider.dart';
import '../../components/common/text.dart';
import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/page_content.dart';
import '../../core/equalizer/index.dart';
import '../../core/source_repo.dart' show isOfficialSourceRepo, refOf, sourceRepoOf;
import '../../core/theme_engine/registry.dart' show localizedText;
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../store/setting/hook.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';

/// 均衡器页：总开关、频响曲线、选择均衡器脚本、调节所选脚本的选项。
///
/// 脚本的导入、源仓库、检查更新和删除都放在「源管理 › 均衡器」，本页只提供入口。
class EqualizerScreen extends StatefulWidget {
  final String componentId;
  const EqualizerScreen({super.key, required this.componentId});

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  bool _loading = true;

  // 正在拖动、尚未提交的滑杆值，按选项 key 存放；拖动期间只预览，松手才提交。
  final Map<String, double> _dragging = {};

  @override
  void initState() {
    super.initState();
    equalizerRegistryRevision.addListener(_changed);
    currentEqualizerChain.addListener(_changed);
    equalizerError.addListener(_changed);
    unawaited(_load());
  }

  Future<void> _load() async {
    await initEqualizerRegistry();
    await describeEqualizers(allEqualizerScripts);
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    equalizerRegistryRevision.removeListener(_changed);
    currentEqualizerChain.removeListener(_changed);
    equalizerError.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _pop() => navigations.pop(widget.componentId);

  // ---------------------------------------------------------------- 选项

  Map<String, dynamic> _valuesOf(EqualizerScript s, EqualizerDescriptor d) => {...d.defaults, ...equalizerOptionValues(s.id)};

  Future<void> _commit(EqualizerScript s, Map<String, dynamic> values) async {
    await commitEqualizerOptions(s.id, values);
    _dragging.clear();
    if (mounted) setState(() {});
  }

  void _drag(EqualizerScript s, EqualizerDescriptor d, String key, double v) {
    setState(() => _dragging[key] = v);
    previewEqualizerOptions({..._valuesOf(s, d), ..._dragging});
  }

  void _dragEnd(EqualizerScript s, EqualizerDescriptor d, Map<String, dynamic> o, double v) {
    final key = o['key'] as String;
    final values = {..._valuesOf(s, d), ..._dragging, key: _snap(v, (o['min'] as num).toDouble(), (o['step'] as num?)?.toDouble())};
    unawaited(_commit(s, values));
  }

  // 把值对齐到从 min 起的 step 网格，并按 step 的小数位数取整，避免浮点误差写进设置。
  double _snap(double v, double min, double? step) {
    if (step == null || step <= 0) return v;
    final n = ((v - min) / step).round();
    final digits = step.toString().contains('.') ? step.toString().split('.').last.length : 0;
    return double.parse((min + n * step).toStringAsFixed(digits));
  }

  String _formatSlider(Map<String, dynamic> o, double v) {
    if (o['format'] == 'percent') return '${(v * 100).round()}%';
    final step = (o['step'] as num?)?.toDouble();
    final digits = step == null ? 1 : (step.toString().contains('.') ? step.toString().split('.').last.length : 0);
    final text = v.toStringAsFixed(digits);
    final unit = o['unit']?.toString() ?? '';
    final signed = unit == 'dB' && v > 0 ? '+$text' : text;
    return unit.isEmpty ? signed : '$signed $unit';
  }

  Future<void> _pickSelect(EqualizerScript s, EqualizerDescriptor d, Map<String, dynamic> o) async {
    final items = (o['items'] as List).cast<Map>();
    final r = await showIosActionSheet(
      context: context,
      title: localizedText(o['label']),
      actions: [
        for (final it in items) IosAlertAction(localizedText(it['label'])),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    if (r == null || r < 0 || r >= items.length) return;
    IosHaptics.selection();
    await _commit(s, {..._valuesOf(s, d), o['key'] as String: items[r]['value'].toString()});
  }

  Future<void> _pickPreset(EqualizerScript s, EqualizerDescriptor d) async {
    final r = await showIosActionSheet(
      context: context,
      title: i18n.t('equalizer_preset'),
      actions: [
        for (final p in d.presets) IosAlertAction(localizedText(p['name'])),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    if (r == null || r < 0 || r >= d.presets.length) return;
    IosHaptics.selection();
    final values = (d.presets[r]['values'] as Map).cast<String, dynamic>();
    await _commit(s, {...d.defaults, ...values});
  }

  // ---------------------------------------------------------------- 界面

  @override
  Widget build(BuildContext context) {
    return PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IosNavBar(title: i18n.t('equalizer_title'), onBack: _pop),
          Expanded(
            child: SettingValueBuilder<bool>(
              settingKey: enableSettingKey,
              builder: (context, enabled) => SettingValueBuilder<dynamic>(
                settingKey: idSettingKey,
                builder: (context, _) => _content(context, enabled),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, bool enabled) {
    final theme = context.theme;
    final selected = selectedEqualizerScript;
    final descriptor = selected == null ? null : cachedEqualizerDescriptor(selected);
    final error = equalizerError.value;
    final chain = currentEqualizerChain.value;
    // 已开启但没有任何滤波器和前级增益（例如「平直」预设），声音不会变化，提示去选预设。
    final flat = enabled && error == null && chain.stages.isEmpty && chain.preamp == 0;
    return ListView(
      padding: EdgeInsets.only(top: scaleSizeH(8), bottom: scaleSizeH(40)),
      children: [
        IosSection(
          footer: error != null && enabled
              ? i18n.t('equalizer_script_error')
              : flat
                  ? i18n.t('equalizer_flat_tip')
                  : i18n.t('equalizer_enable_tip'),
          children: [
            IosSwitchRow(
              title: i18n.t('equalizer_enable'),
              leading: const IosIconTile(CupertinoIcons.slider_horizontal_3),
              value: enabled,
              onChanged: setEqualizerEnabled,
            ),
            IosRowShell(
              padding: EdgeInsets.fromLTRB(IosMetrics.rowInset, scaleSizeH(4), IosMetrics.rowInset, scaleSizeH(10)),
              child: _ResponseCurve(chain: chain, active: enabled && error == null),
            ),
          ],
        ),
        _listSection(context, selected),
        if (selected != null) ..._adjustSections(context, selected, descriptor),
        // 导入、仓库、检查更新、删除统一在「源管理 › 均衡器」里处理。
        IosSection(
          footer: i18n.t('equalizer_manage_sources_tip'),
          children: [
            IosRow(
              title: i18n.t('equalizer_manage_sources'),
              leading: const IosIconTile(CupertinoIcons.square_stack_3d_up_fill, color: IosTileColor.pink),
              value: _repoCount == 0 ? null : i18n.t('source_manage_repo_count_short', {'count': _repoCount}),
              chevron: true,
              onTap: () => navigations.pushSourceManageScreen(widget.componentId, 'equalizer'),
            ),
          ],
        ),
        if (_loading)
          Padding(
            padding: EdgeInsets.only(top: scaleSizeH(12)),
            child: Center(child: MuseloText('…', size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme))),
          ),
      ],
    );
  }

  // 提供了均衡器脚本的源仓库数。
  int get _repoCount => {for (final s in importedEqualizerScripts) if (sourceRepoOf(s.repo) != null) s.repo}.length;

  String _subtitleOf(EqualizerScript s) {
    final error = equalizerDescribeError(s);
    if (error != null) return i18n.t('equalizer_script_error');
    final repo = sourceRepoOf(s.repo);
    final parts = [
      if ((s.meta.version ?? '').isNotEmpty) 'v${s.meta.version}',
      if ((s.meta.author ?? '').isNotEmpty) s.meta.author!,
      if (s.builtin)
        i18n.t('equalizer_builtin')
      else if (repo != null)
        isOfficialSourceRepo(repo) ? i18n.t('equalizer_official') : refOf(repo).fullName
      else
        i18n.t('equalizer_local'),
    ];
    final desc = s.meta.description;
    return [parts.join(' · '), if (desc.isNotEmpty) desc].join('\n');
  }

  Widget _listSection(BuildContext context, EqualizerScript? selected) {
    final scripts = allEqualizerScripts;
    return IosSection(
      header: i18n.t('equalizer_section_list'),
      children: [
        IosRowDivided(children: [
          for (final s in scripts)
            IosRow(
              title: s.name,
              subtitle: _subtitleOf(s),
              checked: s.id == selected?.id,
              disabled: equalizerDescribeError(s) != null,
              onTap: () {
                IosHaptics.selection();
                _dragging.clear();
                selectEqualizer(s.id);
              },
            ),
        ]),
      ],
    );
  }

  List<Widget> _adjustSections(BuildContext context, EqualizerScript s, EqualizerDescriptor? d) {
    final theme = context.theme;
    if (d == null) return const [];
    final values = {..._valuesOf(s, d), ..._dragging};
    final bands = [for (final o in d.options) if (o['type'] == 'slider' && o['band'] == true) o];
    final others = [for (final o in d.options) if (!(o['type'] == 'slider' && o['band'] == true)) o];
    final preset = d.presetNameOf(values);
    final preamp = currentEqualizerChain.value.preamp;
    return [
      IosSection(
        header: '${i18n.t('equalizer_section_adjust')} · ${s.name}',
        footer: preamp < 0 ? i18n.t('equalizer_preamp', {'value': preamp.toStringAsFixed(1)}) : null,
        children: [
          IosRowDivided(children: [
            if (d.presets.isNotEmpty)
              IosRow(
                title: i18n.t('equalizer_preset'),
                value: preset ?? i18n.t('equalizer_preset_custom'),
                chevron: true,
                onTap: () => _pickPreset(s, d),
              ),
            if (bands.isNotEmpty) _faders(context, s, d, bands, values),
            for (final o in others) _optionRow(context, s, d, o, values),
            if (d.options.isEmpty)
              IosRowShell(child: MuseloText(i18n.t('equalizer_no_options'), size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme))),
            if (d.options.isNotEmpty)
              IosRow(title: i18n.t('equalizer_reset'), tinted: true, onTap: () => _commit(s, d.defaults)),
          ]),
        ],
      ),
    ];
  }

  // 标记为 band 的滑杆显示成一排竖向推子，与常见的图示均衡器一样，频率从左到右由低到高。
  Widget _faders(BuildContext context, EqualizerScript s, EqualizerDescriptor d, List<Map<String, dynamic>> bands, Map<String, dynamic> values) {
    final theme = context.theme;
    final height = scaleSizeH(170);
    return IosRowShell(
      padding: EdgeInsets.fromLTRB(scaleSizeW(8), scaleSizeH(10), scaleSizeW(8), scaleSizeH(8)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final o in bands)
            Expanded(
              child: Builder(builder: (context) {
                final key = o['key'] as String;
                final min = (o['min'] as num).toDouble();
                final max = (o['max'] as num).toDouble();
                final v = ((values[key] as num?)?.toDouble() ?? 0).clamp(min, max).toDouble();
                return Semantics(
                  label: '${localizedText(o['label'])} Hz',
                  value: _formatSlider(o, v),
                  child: Column(children: [
                    MuseloText(
                      v == 0 ? '0' : (v > 0 ? '+' : '') + v.toStringAsFixed(v.truncateToDouble() == v ? 0 : 1),
                      size: IosType.ptCaption2,
                      color: IosColors.secondaryLabel(theme),
                    ),
                    SizedBox(
                      height: height,
                      child: RotatedBox(
                        quarterTurns: 3,
                        child: MuseloSlider(
                          value: v,
                          minimumValue: min,
                          maximumValue: max,
                          step: (o['step'] as num?)?.toDouble(),
                          onValueChange: (nv) => _drag(s, d, key, nv),
                          onSlidingComplete: (nv) => _dragEnd(s, d, o, nv),
                        ),
                      ),
                    ),
                    MuseloText(localizedText(o['label']), size: IosType.ptCaption2, color: IosColors.label(theme)),
                  ]),
                );
              }),
            ),
        ],
      ),
    );
  }

  Widget _optionRow(BuildContext context, EqualizerScript s, EqualizerDescriptor d, Map<String, dynamic> o, Map<String, dynamic> values) {
    final theme = context.theme;
    final key = o['key'] as String;
    final label = localizedText(o['label']);
    final desc = localizedText(o['description']);
    final value = values[key];
    switch (o['type']) {
      case 'switch':
        return IosSwitchRow(
          title: label,
          subtitle: desc.isEmpty ? null : desc,
          value: value == true,
          onChanged: (v) => _commit(s, {..._valuesOf(s, d), key: v}),
        );
      case 'select':
        final items = (o['items'] as List).cast<Map>();
        final item = items.where((it) => it['value'] == value).firstOrNull;
        return IosRow(
          title: label,
          subtitle: desc.isEmpty ? null : desc,
          value: item == null ? '' : localizedText(item['label']),
          chevron: true,
          onTap: () => _pickSelect(s, d, o),
        );
      case 'slider':
        final min = (o['min'] as num).toDouble();
        final max = (o['max'] as num).toDouble();
        final v = ((value as num?)?.toDouble() ?? min).clamp(min, max).toDouble();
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
                step: (o['step'] as num?)?.toDouble(),
                onValueChange: (nv) => _drag(s, d, key, nv),
                onSlidingComplete: (nv) => _dragEnd(s, d, o, nv),
              ),
            ],
          ),
        );
    }
    return const SizedBox.shrink();
  }
}

// 频响曲线：横轴 20 Hz ~ 20 kHz（对数刻度），纵轴 ±15 dB，超出时按 5 dB 向上取整放大量程。曲线不含前级增益。
// 未生效（关闭或脚本出错）时画一条灰色的平线。
class _ResponseCurve extends StatelessWidget {
  final EqualizerChain chain;
  final bool active;
  const _ResponseCurve({required this.chain, required this.active});

  // 采样频率：20 Hz 到 20 kHz 之间按对数均匀取 161 个点。
  static final List<double> _freqs = List.generate(161, (i) => 20 * math.pow(1000, i / 160).toDouble());

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final response = active ? equalizerResponse(chain, _freqs) : List<double>.filled(_freqs.length, 0);
    return SizedBox(
      height: scaleSizeH(120),
      child: CustomPaint(
        painter: _CurvePainter(
          response: response,
          line: active ? IosColors.tint(theme) : IosColors.tertiaryLabel(theme),
          grid: IosColors.separator(theme),
          label: IosColors.tertiaryLabel(theme),
          fontSize: IosType.ptCaption2,
        ),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  final List<double> response;
  final Color line;
  final Color grid;
  final Color label;
  final double fontSize;
  _CurvePainter({required this.response, required this.line, required this.grid, required this.label, required this.fontSize});

  double _x(double f, double w) => w * (math.log(f / 20) / math.log(1000));

  void _text(Canvas canvas, String text, Offset at, {bool right = false}) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: label, fontSize: fontSize)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, right ? at - Offset(tp.width, 0) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height - fontSize * 1.6;
    final peak = response.fold<double>(0, (m, v) => math.max(m, v.abs()));
    final range = peak <= 15 ? 15.0 : (peak / 5).ceil() * 5.0;
    double y(double db) => h / 2 - db / range * (h / 2);
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 0.5;
    for (final db in [range, range / 2, 0.0, -range / 2, -range]) {
      canvas.drawLine(Offset(0, y(db)), Offset(w, y(db)), gridPaint..strokeWidth = db == 0 ? 1 : 0.5);
    }
    for (final (f, t) in [(100.0, '100'), (1000.0, '1K'), (10000.0, '10K')]) {
      final x = _x(f, w);
      canvas.drawLine(Offset(x, 0), Offset(x, h), gridPaint..strokeWidth = 0.5);
      _text(canvas, t, Offset(x + 2, h + 2));
    }
    _text(canvas, '+${range.round()} dB', Offset(w, 0), right: true);
    _text(canvas, '-${range.round()} dB', Offset(w, h - fontSize * 1.3), right: true);

    final path = Path();
    for (var i = 0; i < response.length; i++) {
      final f = 20 * math.pow(1000, i / (response.length - 1)).toDouble();
      final p = Offset(_x(f, w), y(response[i]));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    final fill = Path.from(path)
      ..lineTo(w, y(0))
      ..lineTo(0, y(0))
      ..close();
    canvas.drawPath(fill, Paint()..color = line.withValues(alpha: 0.12));
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.line != line || old.grid != grid || old.label != label || !_listEquals(old.response, response);

  static bool _listEquals(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
