import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/components/ios/ios_pull_down_menu.dart';

void main() {
  Future<BuildContext> pumpHost(WidgetTester tester, {Alignment at = Alignment.topLeft}) async {
    // 测试画布与 MediaQuery 一致（400×800），锚点在底部时才真的贴着屏幕底边
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext anchor;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(400, 800)),
        child: Overlay(initialEntries: [
          OverlayEntry(
            builder: (_) => Align(
              alignment: at,
              child: Builder(builder: (context) {
                anchor = context;
                return const SizedBox(width: 40, height: 40);
              }),
            ),
          ),
        ]),
      ),
    ));
    return anchor;
  }

  const sections = [
    IosMenuSection<String>(title: 'Sort', [
      IosMenuItem('new', 'Latest', checked: true),
      IosMenuItem('hot', 'Top'),
    ]),
    IosMenuSection<String>([IosMenuItem('open', 'Open Link…')]),
  ];

  testWidgets('selecting a row returns its id and marks the checked row as selected', (tester) async {
    final anchor = await pumpHost(tester);
    String? result = 'unset';
    showIosPullDownMenu<String>(context: anchor, sections: sections).then((r) => result = r);
    await tester.pumpAndSettle();

    expect(find.text('Sort'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('Latest')), matchesSemantics(
      label: 'Latest', isButton: true, hasEnabledState: true, isEnabled: true, hasSelectedState: true, isSelected: true,
      hasTapAction: true,
    ));
    // 锚点在左上角：菜单在锚点下方展开，与锚点首边对齐。
    final menuTop = tester.getTopLeft(find.text('Sort')).dy;
    expect(menuTop, greaterThan(40));

    await tester.tap(find.text('Top'));
    await tester.pumpAndSettle();
    expect(result, 'hot');
    expect(find.text('Top'), findsNothing);
  });

  testWidgets('tapping outside dismisses with null; bottom anchors open upward', (tester) async {
    final anchor = await pumpHost(tester, at: Alignment.bottomRight);
    String? result = 'unset';
    showIosPullDownMenu<String>(context: anchor, sections: sections).then((r) => result = r);
    await tester.pumpAndSettle();

    final openRect = tester.getRect(find.text('Open Link…'));
    expect(openRect.bottom, lessThan(760));
    expect(openRect.right, lessThanOrEqualTo(400));

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Latest'), findsNothing);
  });

  testWidgets('a long menu that does not fit below but fits above opens upward', (tester) async {
    // 锚点约在 y=437–477：下方约 300pt、上方约 415pt；8 项约 352pt 只在上方放得下
    final anchor = await pumpHost(tester, at: const Alignment(0, 0.15));
    final top = tester.getTopLeft(find.byType(SizedBox).last).dy;
    showIosPullDownMenu<int>(context: anchor, sections: [
      IosMenuSection<int>([for (var i = 1; i <= 8; i++) IosMenuItem(i, 'Item $i')]),
    ]);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('Item 8')).dy, lessThanOrEqualTo(top));
    expect(find.text('Item 1'), findsOneWidget);
  });

  group('desktop menu keyboard', () {
    const desktopSections = [
      IosMenuSection<String>([
        IosMenuItem('a', 'Alpha'),
        IosMenuItem('b', 'Beta', disabled: true),
        IosMenuItem('c', 'Charlie'),
      ]),
      IosMenuSection<String>([IosMenuItem('d', 'Delta'), IosMenuItem('c2', 'Cobalt')]),
    ];

    Future<String?> Function() open(WidgetTester tester, BuildContext anchor) {
      String? result = 'unset';
      showIosPullDownMenu<String>(context: anchor, sections: desktopSections).then((r) => result = r);
      return () async => result;
    }

    testWidgets('arrows skip disabled rows and wrap, Return selects', (tester) async {
      final anchor = await pumpHost(tester);
      final result = open(tester, anchor);
      await tester.pumpAndSettle();
      // 打开时没有高亮：回车不选任何项
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(await result(), 'unset');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // Alpha
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // Beta 禁用，跳到 Charlie
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // 回到 Alpha
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // 循环到最后一项 Cobalt
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(await result(), 'c2');
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('type-select jumps to the first matching row, Space selects', (tester) async {
      final anchor = await pumpHost(tester);
      final result = open(tester, anchor);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC, character: 'c');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(await result(), 'c');
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('Escape closes with null', (tester) async {
      final anchor = await pumpHost(tester);
      final result = open(tester, anchor);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(await result(), isNull);
      expect(find.text('Alpha'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });

  testWidgets('pickIosMenuItemByLabel picks the matching enabled row without showing the menu', (tester) async {
    final anchor = await pumpHost(tester);
    String? result = 'unset';
    final picked = pickIosMenuItemByLabel('Top', () {
      showIosPullDownMenu<String>(context: anchor, sections: sections).then((r) => result = r);
    });
    await tester.pump();
    expect(await picked, isTrue);
    expect(result, 'hot');
    expect(find.text('Latest'), findsNothing);

    final missing = pickIosMenuItemByLabel('Nope', () {
      showIosPullDownMenu<String>(context: anchor, sections: sections).then((r) => result = r);
    });
    await tester.pump();
    expect(await missing, isFalse);
    expect(result, isNull);
    // 用掉之后下一次正常弹出
    showIosPullDownMenu<String>(context: anchor, sections: sections);
    await tester.pumpAndSettle();
    expect(find.text('Latest'), findsOneWidget);
  });
}
