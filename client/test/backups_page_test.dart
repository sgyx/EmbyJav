import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/backend/import_tool.dart';
import 'package:localemby/emby/emby_client.dart';
import 'package:localemby/library/library_repository.dart';
import 'package:localemby/session_store.dart';
import 'package:localemby/ui/app_shell.dart';
import 'package:localemby/ui/backups_page.dart';
import 'package:localemby/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 有视频的备份（导入替换下来的旧版本）删除前必须多勾一下；没视频的直接能删。
void main() {
  BackupBatch batch(String kind, int videos) => BackupBatch(
    kind: kind,
    name: '20261028-120000-abcd',
    created: '2026-10-28 12:00:00',
    undone: false,
    undoable: true,
    items: 1,
    files: 2,
    size: 1 << 30,
    videos: videos,
  );

  Future<void> open(WidgetTester tester, BackupBatch b) async {
    SharedPreferences.setMockInitialValues({});
    final client = EmbyClient(server: 'http://127.0.0.1:1', deviceId: 't');
    final services = AppServices(
      client: client,
      store: SessionStore(),
      repo: LibraryRepository(client, 'lib'),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: BackupsPage(
          services: services,
          initialList: BackupList(
            root: 'Z:/_localemby_backup',
            kinds: [BackupKind(id: b.kind, title: '类型', about: '说明')],
            batches: [b],
          ),
        ),
      ),
    );
    await tester.tap(find.widgetWithText(TextButton, '删除'));
    await tester.pumpAndSettle();
  }

  FilledButton confirm(WidgetTester tester) => tester.widget<FilledButton>(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(FilledButton),
    ),
  );

  testWidgets('有视频：勾了才能删', (tester) async {
    await open(tester, batch('import', 3));
    expect(find.textContaining('还能撤回，删了就不能撤回了'), findsOneWidget);
    expect(confirm(tester).onPressed, isNull);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    expect(confirm(tester).onPressed, isNotNull);
  });

  testWidgets('没视频：直接能删', (tester) async {
    await open(tester, batch('cleanup', 0));
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(confirm(tester).onPressed, isNotNull);
  });
}
