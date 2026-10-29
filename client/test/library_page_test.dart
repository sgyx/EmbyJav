import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';
import 'package:localemby/emby/models.dart';
import 'package:localemby/library/library_repository.dart';
import 'package:localemby/library/work.dart';
import 'package:localemby/session_store.dart';
import 'package:localemby/ui/app_shell.dart';
import 'package:localemby/ui/library_browser_page.dart';
import 'package:localemby/ui/theme.dart';
import 'package:localemby/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 片库页在手机上的三件事（2026-10-29 用户在安卓上提的）：
/// 切走再切回来筛选和排序还在；排序一整排都看得到；往下滑顶部收起、往上滑一点筛选区回来。
void main() {
  late AppServices services;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final client = EmbyClient(
      server: 'http://127.0.0.1:1',
      deviceId: 't',
      userId: 'u',
      token: 'tk',
    );
    final repo = LibraryRepository(client, 'lib')
      ..works = groupWorks([
        for (var i = 1; i <= 60; i++)
          EmbyItem.fromJson({
            'Id': '$i',
            'Name': 'ABF-${100 + i}',
            'Type': 'Movie',
            'ProviderIds': {'num': 'ABF-${100 + i}'},
            'Path': '/v/ABF-${100 + i}.mp4',
            'DateCreated': '2026-10-01T00:00:00Z',
            'UserData': {'Played': i.isEven},
          }),
      ]);
    services = AppServices(client: client, store: SessionStore(), repo: repo);
  });

  /// 和 AppShell 一样：一个路由里按开关显示片库或别的页面（切标签页时片库被拆掉）。
  Widget shell(ValueNotifier<bool> showLibrary) => MaterialApp(
    theme: buildTheme(Brightness.dark),
    home: ValueListenableBuilder<bool>(
      valueListenable: showLibrary,
      builder: (_, show, _) => show
          ? LibraryBrowserPage(
              key: const ValueKey('library'),
              services: services,
              title: '片库',
            )
          : const Scaffold(body: Text('首页')),
    ),
  );

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('切到别的页面再切回来，筛选和排序还在', (tester) async {
    await phone(tester);
    final show = ValueNotifier(true);
    await tester.pumpWidget(shell(show));

    await tester.tap(find.text(WorkFlag.unwatched.label));
    await tester.tap(find.text(WorkSort.code.label));
    await tester.pump();
    expect(find.text('30 部符合'), findsOneWidget);

    show.value = false;
    await tester.pump();
    expect(find.text('首页'), findsOneWidget);
    show.value = true;
    await tester.pump();

    expect(find.text('30 部符合'), findsOneWidget);
    expect(find.text('${WorkSort.code.label} ↓'), findsOneWidget);
  });

  testWidgets('手机上排序每一项都完整显示在屏幕里', (tester) async {
    await phone(tester);
    await tester.pumpWidget(shell(ValueNotifier(true)));

    for (final s in WorkSort.values) {
      final label = find.descendant(
        of: find.byType(SortButtons<WorkSort>),
        matching: find.textContaining(s.label),
      );
      final rect = tester.getRect(label);
      expect(rect.left, greaterThanOrEqualTo(0), reason: s.label);
      expect(rect.right, lessThanOrEqualTo(390), reason: s.label);
      await tester.tap(label, warnIfMissed: true);
    }
  });

  testWidgets('往下滑顶部收起，往上滑一点筛选区回来', (tester) async {
    await phone(tester);
    await tester.pumpWidget(shell(ValueNotifier(true)));
    final filter = find.byType(FilterPanel);
    final search = find.byType(SearchPill).hitTestable();
    expect(search, findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    // 收起：搜索框和筛选区都滚出了屏幕
    expect(search, findsNothing);
    expect(
      filter.hitTestable(),
      findsNothing,
      reason: '往下滑后筛选区应该收起',
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 80));
    await tester.pumpAndSettle();
    // 往上滑一点：筛选区浮回顶上，搜索框还在上面没出来
    expect(filter.hitTestable(), findsOneWidget);
    expect(tester.getRect(filter).top, lessThan(40));
    expect(search, findsNothing);
  });
}
