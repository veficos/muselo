import 'package:flutter/widgets.dart';

import '../constant.dart';
import 'control_btn.dart';
import 'play_info.dart';

class Player extends StatelessWidget {
  const Player({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.only(start: marginLeft),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: ControlBtn()),
          PlayInfo(),
        ]),
      );
}
