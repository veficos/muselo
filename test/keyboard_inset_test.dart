import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/native_modules/keyboard.dart';

void main() {
  testWidgets('iOS keyboard events follow viewInsets minus the bottom safe area', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    tester.view.devicePixelRatio = 3;
    tester.view.viewPadding = const FakeViewPadding(bottom: 34 * 3);
    addTearDown(tester.view.reset);

    final events = <(bool, double)>[];
    final keyboard = NativeKeyboard();
    final remove = keyboard.addListener((shown, height) => events.add((shown, height)));
    await tester.pumpWidget(const SizedBox());
    expect(events, isEmpty);

    tester.view.viewInsets = const FakeViewPadding(bottom: 100 * 3);
    await tester.pump();
    expect(events, [(true, 66.0)]);

    tester.view.viewInsets = const FakeViewPadding(bottom: 200 * 3);
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 3);
    await tester.pump();
    expect(events.length, 1);
    await tester.pump(const Duration(milliseconds: 150));
    expect(events.last, (true, 302.0));

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(events.last, (false, 0.0));
    expect(events.length, 3);

    remove();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Android keyboard events also follow viewInsets', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.devicePixelRatio = 2;
    tester.view.viewPadding = const FakeViewPadding(bottom: 24 * 2);
    addTearDown(tester.view.reset);

    final events = <(bool, double)>[];
    final remove = NativeKeyboard().addListener((shown, height) => events.add((shown, height)));
    await tester.pumpWidget(const SizedBox());
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 2);
    await tester.pump();
    expect(events, [(true, 276.0)]);

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(events.last, (false, 0.0));

    remove();
    debugDefaultTargetPlatformOverride = null;
  });
}
