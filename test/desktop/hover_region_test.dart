import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/desktop/shell/controls.dart';

/// 包上 WidgetsApp 默认的快捷键与动作（Tab 切焦点、回车/空格激活）。真实应用里这些由 MaterialApp 提供，
/// 测试只挂裸 widget，需要手动补上。
Widget _app(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: Shortcuts(
        shortcuts: WidgetsApp.defaultShortcuts,
        child: Actions(actions: WidgetsApp.defaultActions, child: FocusScope(autofocus: true, child: child)),
      ),
    );

void main() {
  testWidgets('DesktopHoverRegion is Tab-focusable, activates with Return / Space, ring only for keyboard', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(
      Center(
        child: DesktopHoverRegion(
          onTap: () => taps++,
          semanticLabel: 'Open',
          builder: (context, hover) => const SizedBox(width: 80, height: 24),
        ),
      ),
    ));
    BoxDecoration ring() => tester.widget<DecoratedBox>(find.descendant(of: find.byType(DesktopFocusRing), matching: find.byType(DecoratedBox))).decoration as BoxDecoration;

    // 鼠标点击会触发回调，但不显示焦点环；焦点环只在键盘操作时出现。
    await tester.tap(find.byType(DesktopHoverRegion));
    await tester.pump();
    expect(taps, 1);
    expect(ring().border, isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(ring().border, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(taps, 3);
  });

  testWidgets('a disabled DesktopHoverRegion is skipped by Tab and still reports hover', (tester) async {
    await tester.pumpWidget(_app(
      Center(
        child: DesktopHoverRegion(
          onTap: null,
          builder: (context, hover) => SizedBox(width: 80, height: 24, child: Text(hover ? 'hover' : 'idle')),
        ),
      ),
    ));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<DesktopHoverRegion>(), isNull);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(find.byType(DesktopHoverRegion)));
    await tester.pump();
    expect(find.text('hover'), findsOneWidget);
    await gesture.removePointer();
  });
}
