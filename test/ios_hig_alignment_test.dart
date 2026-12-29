import 'dart:ui' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/components/ios/ios_alert.dart';
import 'package:muselo/components/ios/ios_sheet.dart';
import 'package:muselo/components/ios/ios_theme.dart';
import 'package:muselo/components/player/progress_bar.dart';
import 'package:muselo/store/setting/state.dart';

void main() {
  Future<BuildContext> pumpHost(WidgetTester tester, {Widget? child}) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext host;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(400, 800)),
        child: Overlay(initialEntries: [
          OverlayEntry(
            builder: (_) => Builder(builder: (context) {
              host = context;
              return child ?? const SizedBox.expand();
            }),
          ),
        ]),
      ),
    ));
    return host;
  }

  testWidgets('alert ignores taps on the scrim and closes only through a button', (tester) async {
    final host = await pumpHost(tester);
    int? result = -1;
    var done = false;
    showIosAlert(context: host, title: 'Delete?', actions: const [
      IosAlertAction('Cancel', cancel: true),
      IosAlertAction('Delete', destructive: true),
    ]).then((r) {
      result = r;
      done = true;
    });
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Delete?'), findsOneWidget);
    expect(done, isFalse);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(result, 0);
  });

  testWidgets('action sheet still closes on scrim tap', (tester) async {
    final host = await pumpHost(tester);
    var done = false;
    showIosActionSheet(context: host, actions: const [IosAlertAction('Share')]).then((_) => done = true);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(done, isTrue);
  });

  testWidgets('haptics respect the common.haptics setting', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments as String);
      return null;
    });
    addTearDown(() => settingState.setting.remove('common.haptics'));
    IosHaptics.selection();
    expect(calls, ['HapticFeedbackType.selectionClick']);
    settingState.setting['common.haptics'] = false;
    IosHaptics.selection();
    IosHaptics.medium();
    IosHaptics.warning();
    expect(calls, hasLength(1));
  });

  Widget sheet({VoidCallback? onDismiss, bool detents = false}) => Align(
        alignment: Alignment.bottomCenter,
        child: IosSheetDrag(
          onDismiss: onDismiss,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 700),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              IosSheetDrag.handle(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  IosSheetDrag.grabber(),
                  const SizedBox(key: ValueKey('header'), height: 48),
                ]),
              ),
              Flexible(
                child: detents
                    ? const IosSheetDetents(child: SizedBox.expand(key: ValueKey('body')))
                    : const SizedBox(key: ValueKey('body'), height: 200),
              ),
            ]),
          ),
        ),
      );

  Future<void> pumpSheet(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(data: const MediaQueryData(size: Size(400, 800)), child: child),
    ));
  }

  testWidgets('grabber is only drawn when the sheet can be dragged', (tester) async {
    await pumpSheet(tester, sheet());
    await tester.pump();
    expect(find.byType(IosGrabber), findsNothing);
    await pumpSheet(tester, KeyedSubtree(key: UniqueKey(), child: sheet(onDismiss: () {})));
    await tester.pump();
    expect(find.byType(IosGrabber), findsOneWidget);
  });

  testWidgets('detents: medium → large on drag up, back to medium, then dismiss', (tester) async {
    var dismissed = false;
    await pumpSheet(tester, sheet(onDismiss: () => dismissed = true, detents: true));
    await tester.pumpAndSettle();
    double bodyH() => tester.getSize(find.byKey(const ValueKey('body'))).height;
    expect(bodyH(), 400); // 中档高度：屏幕的一半
    expect(find.byType(IosGrabber), findsOneWidget);

    await tester.drag(find.byKey(const ValueKey('header')), const Offset(0, -250), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(bodyH(), closeTo(700 - 48 - 13, 2)); // 大档高度：父级给出的最大高度
    expect(dismissed, isFalse);

    await tester.drag(find.byKey(const ValueKey('header')), const Offset(0, 250), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(bodyH(), 400);
    expect(dismissed, isFalse);

    await tester.drag(find.byKey(const ValueKey('header')), const Offset(0, 300), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
  });

  testWidgets('progress bar is a slider for VoiceOver / TalkBack', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSheet(tester, const Center(child: MuseloProgressBar(progress: 0.25, duration: 240, buffered: 0.5)));
    final node = tester.getSemantics(find.byType(MuseloProgressBar));
    final data = node.getSemanticsData();
    expect(data.flagsCollection.isSlider, isTrue);
    expect(data.value, '01:00 / 04:00');
    expect(data.increasedValue, '01:10 / 04:00');
    expect(data.decreasedValue, '00:50 / 04:00');
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);
    handle.dispose();
  });
}
