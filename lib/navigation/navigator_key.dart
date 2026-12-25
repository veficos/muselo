import 'package:flutter/widgets.dart';

/// 全局导航 key，供非 Widget 代码弹对话框或跳转页面。
GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
GlobalKey<NavigatorState> get navigatorKey => _navigatorKey;

/// 换一个新的导航 key：新的原生 Activity 会带来新的 Navigator，沿用旧 key 会触发 GlobalKey 重新挂载（reparenting）问题。
void retireNavigatorKey() => _navigatorKey = GlobalKey<NavigatorState>();

/// 根导航器的 context；导航器尚未挂载时为 null。
BuildContext? get rootContext => navigatorKey.currentContext;
