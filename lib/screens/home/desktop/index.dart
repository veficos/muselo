import 'package:flutter/widgets.dart';

import '../../../components/glass/chrome_inset.dart';
import '../../../components/glass/glass.dart';
import '../components/bottom_chrome.dart' show HomeChromeMetrics, homeBottomToolbar;
import '../horizontal/main.dart';

const double _gap = 10;

/// 桌面版（Windows/Linux/macOS）首页的内容区，只放当前分页（[Main]，与手机横屏共用同一套页面）。
///
/// 侧边栏、标题栏里的播放控制和全局快捷键都在窗口外壳里（lib/desktop/shell），推入其他页面时也常驻。
/// 列表多选时的操作栏（[homeBottomToolbar]）浮在内容区底部中央，此时内容区底部让出相应高度。
class DesktopHome extends StatelessWidget {
  const DesktopHome({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Widget?>(
        valueListenable: homeBottomToolbar,
        builder: (context, toolbar, _) => Stack(children: [
          Positioned.fill(
            child: ChromeInset(
              bottom: toolbar == null ? 0 : HomeChromeMetrics.nav + _gap * 2,
              child: const Padding(
                padding: EdgeInsetsDirectional.only(end: 6),
                child: Main(),
              ),
            ),
          ),
          if (toolbar != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: _gap,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: GlassLayer(tintAmount: 0.62, child: toolbar),
                ),
              ),
            ),
        ]),
      );
}
