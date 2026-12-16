import 'package:flutter/widgets.dart';

import '../components/bottom_chrome.dart';
import '../components/home_header.dart';
import 'main.dart';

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
