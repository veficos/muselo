import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/components/ios/ios_edge_swipe_back.dart';

class _Host extends StatefulWidget {
  final void Function(_HostState) onReady;
  const _Host({required this.onReady});
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, value: 1);
  int backs = 0;
  int settled = 0;
  final dragStates = <bool>[];

  @override
  void initState() {
    super.initState();
    widget.onReady(this);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(children: [
          const Positioned.fill(child: SizedBox()),
          IosEdgeSwipeBack(
            controller: c,
            onBack: () => backs++,
            onSettled: () => settled++,
            onDragStateChanged: dragStates.add,
          ),
        ]),
      );
}

void main() {
  testWidgets('拖过一半松手退回，进度跟手', (tester) async {
    late _HostState s;
    await tester.pumpWidget(_Host(onReady: (v) => s = v));
    final w = tester.getSize(find.byType(Stack)).width;
    final g = await tester.startGesture(const Offset(5, 300));
    await g.moveBy(const Offset(30, 0));
    await g.moveBy(Offset(w * 0.3, 0));
    await tester.pump();
    expect(s.c.value, lessThan(0.75));
    await g.moveBy(Offset(w * 0.3, 0));
    await g.up();
    await tester.pumpAndSettle();
    expect(s.backs, 1);
    expect(s.settled, 1);
    expect(s.c.value, 0);
    expect(s.c.isDismissed, isTrue);
    expect(s.dragStates, [true, false]);
  });

  testWidgets('拖得不够松手弹回', (tester) async {
    late _HostState s;
    await tester.pumpWidget(_Host(onReady: (v) => s = v));
    await tester.timedDrag(find.byType(IosEdgeSwipeBack), const Offset(60, 0), const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(s.backs, 0);
    expect(s.settled, 0);
    expect(s.c.value, 1);
  });

  testWidgets('边缘外的拖动不触发', (tester) async {
    late _HostState s;
    await tester.pumpWidget(_Host(onReady: (v) => s = v));
    await tester.dragFrom(const Offset(200, 300), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(s.backs, 0);
    expect(s.c.value, 1);
  });
}
