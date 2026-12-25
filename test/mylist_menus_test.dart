import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/components/common/modal_host.dart';
import 'package:muselo/components/ios/ios_pull_down_menu.dart';
import 'package:muselo/components/ios/ios_toast.dart';

// 收藏页用到的两个 iOS 组件：长按弹出的带预览上下文菜单，以及带「撤销」按钮的 toast。
void main() {
  Future<BuildContext> pumpHost(WidgetTester tester) async {
    late BuildContext anchor;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(400, 800)),
        child: MuseloModalHost(
          child: Overlay(initialEntries: [
            OverlayEntry(
              builder: (_) => Align(
                alignment: const Alignment(0, -0.5),
                child: Builder(builder: (context) {
                  anchor = context;
                  return const SizedBox(width: 360, height: 56);
                }),
              ),
            ),
          ]),
        ),
      ),
    ));
    return anchor;
  }

  const sections = [
    IosMenuSection<String>([IosMenuItem('later', 'Play Later'), IosMenuItem('add', 'Add to…')]),
    IosMenuSection<String>([IosMenuItem('remove', 'Remove', destructive: true)]),
  ];

  testWidgets('context menu shows the preview above the dimmed screen and returns the chosen id', (tester) async {
    final anchor = await pumpHost(tester);
    String? result = 'unset';
    showIosContextMenu<String>(
      context: anchor,
      sections: sections,
      anchor: iosMenuAnchorOf(anchor),
      preview: const Text('Song Preview'),
    ).then((r) => result = r);
    await tester.pumpAndSettle();

    expect(find.text('Song Preview'), findsOneWidget);
    // 菜单应在预览下方展开。
    expect(tester.getTopLeft(find.text('Play Later')).dy, greaterThan(tester.getBottomLeft(find.text('Song Preview')).dy));

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(result, 'remove');
    expect(find.text('Song Preview'), findsNothing);
  });

  testWidgets('tapping the preview closes the context menu without choosing', (tester) async {
    final anchor = await pumpHost(tester);
    String? result = 'unset';
    showIosContextMenu<String>(context: anchor, sections: sections, anchor: iosMenuAnchorOf(anchor), preview: const Text('Song Preview'))
        .then((r) => result = r);
    await tester.pumpAndSettle();
    // 预览内容包在 IgnorePointer 里不接收点击，点击由外层卡片接住并关闭菜单。
    await tester.tap(find.text('Song Preview'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('toast with an action can be tapped and then disappears', (tester) async {
    await pumpHost(tester);
    var undone = 0;
    expect(showIosToast('Removed "Song"', actionLabel: 'Undo', onAction: () => undone++), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('toast with an action goes away by itself after 5 seconds', (tester) async {
    await pumpHost(tester);
    showIosToast('Removed "Song"', actionLabel: 'Undo', onAction: () {});
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 4900));
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
  });
}
