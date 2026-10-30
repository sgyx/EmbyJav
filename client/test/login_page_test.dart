import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';
import 'package:localemby/session_store.dart';
import 'package:localemby/ui/login_page.dart';
import 'package:localemby/ui/theme.dart';
import 'package:localemby/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 登录页兼「换地址」页：最近地址、预填账号、连不上的原因。
void main() {
  test('最近用过的地址：去重、新的在前、最多 5 个', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SessionStore();
    for (final s in ['http://a:8096', 'http://b:8096', 'a:8096/emby/']) {
      await store.save(
        EmbyClient(server: s, deviceId: 't', userId: 'u', token: 'tk'),
        userName: 'sgyx',
      );
    }
    expect(await store.recentServers(), ['http://a:8096', 'http://b:8096']);
    expect(await store.lastUser(), 'sgyx');
    expect((await store.savedToken())?.token, 'tk');
  });

  testWidgets('登录页：显示原因、预填账号、列出最近地址、密码可不填', (tester) async {
    SharedPreferences.setMockInitialValues({
      'server': 'http://192.168.1.10:8096',
      'userId': 'u',
      'token': 'tk',
      'userName': 'sgyx',
      'recentServers': ['http://192.168.1.10:8096', 'http://100.64.0.1:8096'],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: LoginPage(
          store: SessionStore(),
          notice: '连不上 Emby（192.168.1.10:8096）：连接超时。',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('连接超时'), findsOneWidget);
    expect(find.text('sgyx'), findsOneWidget);
    expect(find.text('只换地址时可以不填'), findsOneWidget);
    expect(find.widgetWithText(Pill, '100.64.0.1:8096'), findsOneWidget);

    // 输入框里不显示 http://（用户 2026-10-28 定）
    expect(find.widgetWithText(TextField, '192.168.1.10:8096'), findsOneWidget);
    // 点 Tailscale 地址，服务器栏换成它
    await tester.tap(find.widgetWithText(Pill, '100.64.0.1:8096'));
    await tester.pump();
    expect(find.widgetWithText(TextField, '100.64.0.1:8096'), findsOneWidget);
  });

  testWidgets('从「更换地址」进来能返回', (tester) async {
    SharedPreferences.setMockInitialValues({
      'server': 'http://192.168.1.10:8096',
      'userId': 'u',
      'token': 'tk',
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => LoginPage(store: SessionStore()),
                ),
              ),
              child: const Text('更换地址'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('更换地址'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsNothing);
    expect(find.text('更换地址'), findsOneWidget);
  });
}
