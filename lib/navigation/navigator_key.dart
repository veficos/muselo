import 'package:flutter/widgets.dart';

/// 全局导航 key（用于在非 Widget 代码中弹出对话框 / 跳转页面）
GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
GlobalKey<NavigatorState> get navigatorKey => _navigatorKey;

/// A new native Activity owns a new Navigator; prevent GlobalKey reparenting.
void retireNavigatorKey() => _navigatorKey = GlobalKey<NavigatorState>();

BuildContext? get rootContext => navigatorKey.currentContext;
