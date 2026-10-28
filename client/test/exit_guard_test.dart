import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/ui/exit_guard.dart';

void main() {
  testWidgets('安卓：先交给 onBack，再提示，两秒内第二次才退出', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final exits = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') exits.add('pop');
        return null;
      },
    );
    var onHomeTab = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ExitGuard(
          onBack: () {
            if (onHomeTab) return false;
            onHomeTab = true;
            return true;
          },
          child: const Scaffold(body: Text('首页')),
        ),
      ),
    );

    await tester.binding.handlePopRoute(); // 不在首页：先回首页
    await tester.pump();
    expect(onHomeTab, isTrue);
    expect(find.text('再按一次返回键退出'), findsNothing);

    await tester.binding.handlePopRoute(); // 第一次：提示
    await tester.pump();
    expect(find.text('再按一次返回键退出'), findsOneWidget);
    expect(exits, isEmpty);

    await tester.binding.handlePopRoute(); // 两秒内第二次：退出
    await tester.pump();
    expect(exits, ['pop']);

    debugDefaultTargetPlatformOverride = null;
  });
}
