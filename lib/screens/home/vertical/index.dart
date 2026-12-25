import 'package:flutter/widgets.dart';

import '../components/bottom_chrome.dart';
import '../components/home_header.dart';
import 'main.dart';

/// 手机竖屏的首页布局：顶部 [HomeHeader]，内容区，底部迷你播放器叠在导航胶囊上方浮在内容上。
class Vertical extends StatelessWidget {
  const Vertical({super.key});
  @override
  Widget build(BuildContext context) => const Stack(children: [
        Positioned.fill(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            HomeHeader(),
            Expanded(child: HomeChromeInset(child: Main())),
          ]),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: HomeBottomChrome()),
      ]);
}
