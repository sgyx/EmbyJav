import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/data_dir_migration.dart';

/// 改名前的 Windows 数据目录搬到新目录（lib/data_dir_migration.dart）。
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('migrate_test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('新目录没有的搬过去，已有的不覆盖，搬空了删掉旧目录', () {
    final old = Directory('${tmp.path}/localemby')..createSync();
    File('${old.path}/shared_preferences.json').writeAsStringSync('old');
    File('${old.path}/import_settings.json').writeAsStringSync('old');
    Directory('${old.path}/avatar_backup').createSync();
    File('${old.path}/avatar_backup/batch-1.json').writeAsStringSync('b');
    // 新版启动时 path_provider 已经建好了新目录，用户在新版里重新登录过
    final now = Directory('${tmp.path}/EmbyJav')..createSync();
    File('${now.path}/shared_preferences.json').writeAsStringSync('new');

    moveMissing(old, now);
    expect(
      File('${now.path}/shared_preferences.json').readAsStringSync(),
      'new',
    );
    expect(File('${now.path}/import_settings.json').readAsStringSync(), 'old');
    expect(File('${now.path}/avatar_backup/batch-1.json').existsSync(), isTrue);
    // 没搬的（新目录已有）留在旧目录
    expect(File('${old.path}/shared_preferences.json').existsSync(), isTrue);

    File('${old.path}/shared_preferences.json').deleteSync();
    moveMissing(old, now);
    expect(old.existsSync(), isFalse);
  });
}
