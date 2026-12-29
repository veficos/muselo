import 'package:flutter/widgets.dart';

import '../../../components/common/status_bar.dart';
import '../components/bottom_chrome.dart';
import '../components/home_header.dart';
import 'main.dart';

/// 手机横屏的首页布局：顶部 [HomeHeader]，内容区，底部迷你播放器与导航胶囊并排浮在内容上。
class Horizontal extends StatelessWidget {
  const Horizontal({super.key});
  @override
  Widget build(BuildContext context) {
    return const MuseloStatusBar(
      child: Stack(children: [
        Positioned.fill(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            HomeHeader(),
            Expanded(child: HomeChromeInset(horizontal: true, child: Main())),
          ]),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: HomeBottomChrome(horizontal: true)),
      ]),
    );
  }
}
