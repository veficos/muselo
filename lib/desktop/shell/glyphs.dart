import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

/// 桌面歌词图标：一块屏幕上浮着两行歌词（第二行错开，像双行桌面歌词），
/// 比「词」/「LRC」文字更能看出是「显示在桌面上的歌词」。播放条与「正在播放」共用。
class DesktopLyricGlyph extends StatelessWidget {
  final double size;
  final Color color;
  const DesktopLyricGlyph({super.key, required this.size, required this.color});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _DesktopLyricPainter(color)),
      );
}

class _DesktopLyricPainter extends CustomPainter {
  final Color color;
  const _DesktopLyricPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = (s * 0.08).clamp(1.3, 2.2);
    final outline = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // 屏幕
    canvas.drawRRect(
      RRect.fromLTRBR(s * 0.06, s * 0.12, s * 0.94, s * 0.74, Radius.circular(s * 0.12)),
      outline,
    );
    // 底座
    canvas.drawLine(Offset(s * 0.36, s * 0.9), Offset(s * 0.64, s * 0.9), outline);
    // 两行歌词，略粗于外框，一眼读成「文字行」
    final line = Paint()
      ..color = color
      ..strokeWidth = stroke * 1.15
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(s * 0.24, s * 0.34), Offset(s * 0.66, s * 0.34), line);
    canvas.drawLine(Offset(s * 0.38, s * 0.52), Offset(s * 0.76, s * 0.52), line);
  }

  @override
  bool shouldRepaint(_DesktopLyricPainter old) => old.color != color;
}

/// 歌曲详情（正在播放）图标：一张圆角封面里一个音符。播放条按钮与 ⌘L / Ctrl+L 对应。
class SongDetailGlyph extends StatelessWidget {
  final double size;
  final Color color;
  const SongDetailGlyph({super.key, required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    final stroke = (size * 0.08).clamp(1.3, 2.2);
    return SizedBox.square(
      dimension: size,
      child: Padding(
        padding: EdgeInsets.all(size * 0.08),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: color, width: stroke),
            borderRadius: BorderRadius.circular(size * 0.22),
          ),
          child: Center(child: Icon(CupertinoIcons.music_note, size: size * 0.52, color: color)),
        ),
      ),
    );
  }
}

/// 在 [center] 处画一个向右的圆角实心播放三角形，高 [height]。
///
/// 字体里的 play 字形按包围盒居中，三角形的重心却在离竖边 1/3 宽处，放进圆形按钮里
/// 总显得偏左；而且字形的左右留白随字体、平台与 DPI 取整而变（Windows 上更明显），
/// 靠手调 padding 只能对准一种渲染。这里直接按几何画：重心横向落在 [center]，上下对称。
void paintPlayTriangle(Canvas canvas, Offset center, double height, Color color) {
  // 圆角靠同色粗描边 + 圆形拐角实现，描边会向外扩半个线宽，先把三角形收进去。
  final round = height * 0.14;
  final h = height - round;
  final w = h * 0.88;
  final left = center.dx - w / 3;
  final path = Path()
    ..moveTo(left, center.dy - h / 2)
    ..lineTo(left + w, center.dy)
    ..lineTo(left, center.dy + h / 2)
    ..close();
  canvas.drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true,
  );
  canvas.drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true,
  );
}

/// 自绘播放三角形（见 [paintPlayTriangle]），在 [size] 见方的格子里按重心居中。
class PlayTriangleGlyph extends StatelessWidget {
  final double size;
  final Color color;
  const PlayTriangleGlyph({super.key, required this.size, required this.color});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _PlayTrianglePainter(color)),
      );
}

class _PlayTrianglePainter extends CustomPainter {
  final Color color;
  const _PlayTrianglePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) =>
      paintPlayTriangle(canvas, size.center(Offset.zero), size.height * 0.84, color);

  @override
  bool shouldRepaint(_PlayTrianglePainter old) => old.color != color;
}
