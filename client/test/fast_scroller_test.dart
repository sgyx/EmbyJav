import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/ui/fast_scroller.dart';
import 'package:localemby/ui/theme.dart';

void main() {
  late ScrollController controller;

  Future<void> pump(
    WidgetTester tester, {
    int items = 500,
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark).copyWith(platform: platform),
        home: Scaffold(
          body: FastScroller(
            builder: (context, c) {
              controller = c;
              return ListView.builder(
                controller: c,
                itemExtent: 50,
                itemCount: items,
                itemBuilder: (_, i) => Text('第 $i 行'),
              );
            },
          ),
        ),
      ),
    );
  }

  /// 拖动条那一竖条的中心 x（右边 36 宽）。
  const barX = 400 - 18.0;

  testWidgets('没滑动时不拦触摸，滑一下出现，停下淡出', (tester) async {
    await pump(tester);
    // 没出现时点右边，点的是底下的列表，不会跳
    await tester.tapAt(const Offset(barX, 700));
    await tester.pump();
    expect(controller.offset, 0);

    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    expect(controller.offset, greaterThan(0));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    final before = controller.offset;
    await tester.tapAt(const Offset(barX, 700));
    await tester.pump();
    expect(controller.offset, before, reason: '淡出后又不拦触摸了');
  });

  testWidgets('按住滑块拖到底，列表到底；点轨道中间跳到一半', (tester) async {
    await pump(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pump();

    // 滑块在顶上（滚了 100 / 24200，几乎在最上面）
    final g = await tester.startGesture(const Offset(barX, 20));
    await g.moveBy(const Offset(0, 20));
    await g.moveBy(const Offset(0, 900));
    await tester.pump();
    final max = controller.position.maxScrollExtent;
    expect(controller.offset, max);
    await g.up();
    await tester.pump();

    // 点轨道中间：滑块中心到手指下，大约滚到一半
    await tester.tapAt(const Offset(barX, 400));
    await tester.pump();
    expect(controller.offset / max, closeTo(0.5, 0.05));
  });

  testWidgets('桌面上鼠标移到右边就出现，能拖', (tester) async {
    await pump(tester, platform: TargetPlatform.macOS);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(400 - 10, 400));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(400 - 10, 790));
    await tester.pump();
    expect(controller.offset, controller.position.maxScrollExtent);
    await mouse.removePointer();
  });

  testWidgets('不到两屏不显示', (tester) async {
    await pump(tester, items: 20); // 1000 高，一屏 800
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pump();
    final before = controller.offset;
    await tester.tapAt(const Offset(barX, 790));
    await tester.pump();
    expect(controller.offset, before);
  });
}
