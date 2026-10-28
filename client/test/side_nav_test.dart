import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/ui/side_nav.dart';
import 'package:localemby/ui/theme.dart';

/// 侧栏展开时要有文字。布局测试只查溢出，查不出「文字一直不显示」（2026-10-28 出过：阈值漏算了边框）。
void main() {
  Future<void> pump(WidgetTester tester, {required bool expanded}) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Row(
            children: [
              SideNav(
                expanded: expanded,
                onToggle: () {},
                libraryName: '视频',
                items: [
                  SideNavItem(
                    label: '首页',
                    icon: Icons.home_outlined,
                    selected: true,
                    onTap: () {},
                  ),
                ],
                footer: [
                  SideNavItem(
                    label: '设置',
                    icon: Icons.settings_outlined,
                    selected: false,
                    onTap: () {},
                  ),
                ],
              ),
              const Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('展开时显示文字和片库名', (tester) async {
    await pump(tester, expanded: true);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('EmbyJav'), findsOneWidget);
    expect(find.text('视频'), findsOneWidget);
  });

  testWidgets('收起时只有图标', (tester) async {
    await pump(tester, expanded: false);
    expect(find.text('首页'), findsNothing);
    expect(find.text('EmbyJav'), findsNothing);
  });
}
