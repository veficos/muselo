import 'package:flutter/widgets.dart';

import '../../components/common/image_background.dart';
import '../../theme/color_parser.dart';
import '../../theme/themes/index.dart' show resolveThemeImage;

/// 主题缩略图：按主题脚本的 render 结果画一个迷你界面（壁纸/底色、标题、卡片列表、底部胶囊）。
class ThemePreview extends StatelessWidget {
  final Map<String, dynamic> result;
  final double width;
  final double aspect;
  final BorderRadius? radius;
  const ThemePreview({super.key, required this.result, required this.width, this.aspect = 1.55, this.radius});

  @override
  Widget build(BuildContext context) {
    final palette = (result['palette'] as Map? ?? const {}).cast<String, dynamic>();
    final bg = (result['background'] as Map? ?? const {}).cast<String, dynamic>();
    Color c(String key) => parseColor(palette[key]?.toString());
    final dark = result['dark'] == true;
    final base = c('c-primary-light-1000');
    final app = parseColor(bg['app']?.toString());
    final main = parseColor(bg['main']?.toString());
    final accent = c('c-primary');
    final label = c('c-850');
    final secondary = c('c-450');
    final image = resolveThemeImage(bg['image']?.toString());
    final h = width * aspect;
    final u = width / 70;
    final shape = (result['shape'] as Map? ?? const {});
    final k = shape['radius'] is num ? (shape['radius'] as num).toDouble().clamp(0.0, 2.0) : 1.0;
    final r = radius ?? BorderRadius.circular(width * 0.16);
    // 卡片取内容底板色；底板几乎透明时给一点可见度，避免缩略图里看不出卡片。
    final colors = (result['colors'] as Map? ?? const {}).cast<String, dynamic>();
    final surface = colors['surface'] == null ? null : parseColor(colors['surface'].toString());
    final card = main.a < 0.25 ? (surface ?? (dark ? const Color(0x33FFFFFF) : const Color(0x99FFFFFF))) : main;
    final line = secondary.withValues(alpha: 0.45);

    Widget bar(double f, Color color, double height) => FractionallySizedBox(
      widthFactor: f,
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        height: height,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height / 2)),
      ),
    );

    return ClipRSuperellipse(
      borderRadius: r,
      child: SizedBox(
        width: width,
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: base),
            if (image != null) MuseloImageBackground(source: image, width: width, height: h, backgroundColor: base),
            ColoredBox(color: app),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(7 * u, 10 * u, 7 * u, 7 * u),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(0.55, label, 5 * u),
                  SizedBox(height: 7 * u),
                  Container(
                    padding: EdgeInsets.all(5 * u),
                    decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(5 * u * k)),
                    child: Column(
                      children: [
                        for (var i = 0; i < 3; i++) ...[
                          if (i > 0) SizedBox(height: 5 * u),
                          Row(
                            children: [
                              Container(
                                width: 7 * u,
                                height: 7 * u,
                                decoration: BoxDecoration(color: i == 0 ? accent : line, borderRadius: BorderRadius.circular(2 * u * k)),
                              ),
                              SizedBox(width: 4 * u),
                              Expanded(child: bar(i == 1 ? 0.6 : 0.85, i == 0 ? label.withValues(alpha: 0.8) : line, 3 * u)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Spacer(),
                  bar(0.7, accent, 2 * u),
                  SizedBox(height: 5 * u),
                  Center(
                    child: Container(
                      width: 34 * u,
                      height: 8 * u,
                      decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(4 * u)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
