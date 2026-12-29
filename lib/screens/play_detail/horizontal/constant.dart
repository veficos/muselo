import '../../../utils/pixel_ratio.dart';

/// 横屏播放详情页的左边距（未缩放的设计值与按屏幕缩放后的值）。
const marginLeftRaw = 15.0;
double get marginLeft => scaleSizeW(marginLeftRaw);
