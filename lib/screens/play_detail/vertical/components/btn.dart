import 'package:flutter/widgets.dart';

import '../../components/icon_btn.dart';

import '../../../../config/constant.dart' as constant;
import '../../../../utils/pixel_ratio.dart';

double get headerHeight => scaleSizeH(constant.headerHeight);

class Btn extends StatelessWidget {
  final String icon;
  final Color? color;
  final VoidCallback onPress;
  final VoidCallback? onLongPress;
  const Btn({super.key, required this.icon, this.color, required this.onPress, this.onLongPress});

  /// 供 PlayDetailBtnBuilder 使用
  static Widget build_({required String icon, Color? color, required VoidCallback onPress, VoidCallback? onLongPress}) =>
      Btn(icon: icon, color: color, onPress: onPress, onLongPress: onLongPress);

  @override
  Widget build(BuildContext context) => PlayDetailGlassBtn(icon: icon, color: color, onPress: onPress, onLongPress: onLongPress);
}
