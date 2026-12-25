import 'dart:math' as math;

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../common/button.dart';
import '../common/input.dart';
import '../common/text.dart';
import 'ios_alert.dart';
import 'ios_theme.dart';

// 常用色：iOS 系统色与几种中性色，点一下即可选用。
const _presets = <Color>[
  Color(0xFFFF3B30),
  Color(0xFFFF9500),
  Color(0xFFFFCC00),
  Color(0xFF34C759),
  Color(0xFF00C7BE),
  Color(0xFF30B0C7),
  Color(0xFF007AFF),
  Color(0xFF5856D6),
  Color(0xFF6342E2),
  Color(0xFFAF52DE),
  Color(0xFFFF2D55),
  Color(0xFFA2845E),
  Color(0xFF8E8E93),
  Color(0xFF2F2F2F),
];

/// 颜色转为 `#rrggbb`（忽略透明度）。
String colorToHex(Color c) {
  String h(double v) => (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#${h(c.r)}${h(c.g)}${h(c.b)}';
}

/// 解析 `#rgb` / `#rrggbb`（# 可省略），格式不对返回 null；结果总是不透明。
Color? parseHexColor(String text) {
  var s = text.trim().replaceFirst('#', '');
  if (s.length == 3) s = s.split('').map((c) => '$c$c').join();
  if (s.length != 6 || !RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(s)) return null;
  return Color(0xFF000000 | int.parse(s, radix: 16));
}

/// 取色弹窗：色相、饱和度、亮度三条渐变滑杆，加上十六进制输入与常用色。确定时返回 `#rrggbb`，取消返回 null。
Future<String?> showIosColorPicker({required BuildContext context, required String title, required Color initial}) async {
  final value = ValueNotifier<HSVColor>(HSVColor.fromColor(initial.withValues(alpha: 1)));
  try {
    final result = await showIosAlert(
      context: context,
      title: title,
      content: _ColorPickerBody(value: value),
      actions: [
        IosAlertAction(i18n.t('cancel'), cancel: true),
        IosAlertAction(i18n.t('confirm'), preferred: true),
      ],
    );
    return result == 1 ? colorToHex(value.value.toColor()) : null;
  } finally {
    value.dispose();
  }
}

class _ColorPickerBody extends StatefulWidget {
  final ValueNotifier<HSVColor> value;
  const _ColorPickerBody({required this.value});
  @override
  State<_ColorPickerBody> createState() => _ColorPickerBodyState();
}

class _ColorPickerBodyState extends State<_ColorPickerBody> {
  late final _hex = TextEditingController(text: colorToHex(widget.value.value.toColor()));

  HSVColor get _hsv => widget.value.value;

  void _set(HSVColor c, {bool syncHex = true}) {
    widget.value.value = c;
    if (syncHex) _hex.text = colorToHex(c.toColor());
    setState(() {});
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = _hsv.toColor();
    final gap = SizedBox(height: MuseloSpace.md);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Container(
            width: scaleSizeW(44),
            height: scaleSizeW(44),
            decoration: ShapeDecoration(
              color: color,
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(12))),
                side: BorderSide(color: theme.tokens.separator, width: 0.5),
              ),
            ),
          ),
          SizedBox(width: MuseloSpace.sm),
          Expanded(
            child: MuseloInput(
              controller: _hex,
              size: 15,
              height: scaleSizeH(36),
              maxLength: 7,
              placeholder: '#RRGGBB',
              placeholderColor: theme.tokens.labelTertiary,
              backgroundColor: theme.tokens.inputFill,
              borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10))),
              padding: EdgeInsets.symmetric(horizontal: MuseloSpace.sm + 2),
              returnKeyType: TextInputAction.done,
              // 只在输入完整合法时更新颜色，且不回写输入框，避免打字时被改写。
              onChangeText: (t) {
                final c = parseHexColor(t);
                if (c != null) _set(HSVColor.fromColor(c), syncHex: false);
              },
            ),
          ),
        ]),
        gap,
        _Label(i18n.t('color_picker_hue')),
        _GradientSlider(
          value: _hsv.hue / 360,
          colors: [for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor()],
          onChanged: (v) => _set(_hsv.withHue(v * 360)),
        ),
        gap,
        _Label(i18n.t('color_picker_saturation')),
        _GradientSlider(
          value: _hsv.saturation,
          colors: [_hsv.withSaturation(0).toColor(), _hsv.withSaturation(1).toColor()],
          onChanged: (v) => _set(_hsv.withSaturation(v)),
        ),
        gap,
        _Label(i18n.t('color_picker_brightness')),
        _GradientSlider(
          value: _hsv.value,
          colors: [const Color(0xFF000000), _hsv.withValue(1).toColor()],
          onChanged: (v) => _set(_hsv.withValue(v)),
        ),
        gap,
        // 预设色块外观 26pt；手机端每块的点按区补到 44pt（HIG 最小点按目标），原来 8pt 的间距并入点按区，
        // 色块之间不再留有不可点的空隙。
        Wrap(
          spacing: isDesktopPlatform ? scaleSizeW(8) : 0,
          runSpacing: isDesktopPlatform ? scaleSizeW(8) : 0,
          alignment: WrapAlignment.center,
          children: [
            for (final c in _presets)
              MuseloTouchableOpacity(
                activeOpacity: 0.6,
                onPress: () {
                  IosHaptics.selection();
                  _set(HSVColor.fromColor(c));
                },
                child: SizedBox.square(
                  dimension: isDesktopPlatform ? scaleSizeW(26) : math.max(MuseloSize.touchTarget, scaleSizeW(34)),
                  child: Center(
                  child: Container(
                  width: scaleSizeW(26),
                  height: scaleSizeW(26),
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colorToHex(c) == colorToHex(color) ? theme.tokens.label : theme.tokens.separator,
                      width: colorToHex(c) == colorToHex(color) ? 2 : 0.5,
                    ),
                  ),
                ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: scaleSizeH(4)),
    child: MuseloText(text, size: IosType.ptFootnote, color: context.theme.tokens.labelSecondary),
  );
}

// 渐变轨道 + 白色圆环滑块；点按或拖动设置 0~1 的值。
class _GradientSlider extends StatelessWidget {
  final double value;
  final List<Color> colors;
  final ValueChanged<double> onChanged;
  const _GradientSlider({required this.value, required this.colors, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final h = scaleSizeH(26);
    final thumb = h + scaleSizeW(2);
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        void update(double dx) => onChanged(((dx - thumb / 2) / (w - thumb)).clamp(0.0, 1.0));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => update(d.localPosition.dx),
          onHorizontalDragStart: (d) => update(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => update(d.localPosition.dx),
          child: SizedBox(
            height: thumb,
            child: Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                Container(
                  height: h,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(h / 2),
                    gradient: LinearGradient(colors: colors),
                    border: Border.all(color: context.theme.tokens.separator, width: 0.5),
                  ),
                ),
                Positioned(
                  left: value.clamp(0.0, 1.0) * (w - thumb),
                  child: Container(
                    width: thumb,
                    height: thumb,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0x00000000),
                      border: Border.all(color: const Color(0xFFFFFFFF), width: scaleSizeW(3)),
                      boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
