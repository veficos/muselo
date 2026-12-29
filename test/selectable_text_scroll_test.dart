import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/components/common/rich_text.dart';
import 'package:muselo/main.dart' show MuseloScrollBehavior;

void main() {
  testWidgets('dragging over selectable comment text on iOS scrolls the list', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final controller = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        // 必须用应用自己的滚动行为：它给所有 Scrollable 套上 AlwaysScrollable，被测问题正是由此引起的。
        scrollBehavior: const MuseloScrollBehavior(),
        home: Scaffold(
          body: ListView(
            controller: controller,
            children: [
              for (var i = 0; i < 30; i++)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: MuseloRichText.selectable(
                    TextSpan(text: 'comment $i\nsecond line'),
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.textContaining('comment 2', findRichText: true).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(200));
    debugDefaultTargetPlatformOverride = null;
  });
}
