import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/backend/import_settings.dart';
import 'package:localemby/backend/import_tool.dart';

/// 客户端 → 真的 Python 导入工具（backend/cli.py）→ 假的刮削（backend/tests/fake_scraper.py）。
/// Windows 版客户端就是这样调用的（安装版换成打包好的 exe）。要真的起进程，不和 testWidgets 放一个文件。
void main() {
  late Directory tmp;
  late Directory incoming;
  late Directory library;
  late ImportTool tool;
  late File settingsFile;
  final repo = Directory.current.parent.path; // flutter test 在 client/ 下运行

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('import_tool_test');
    incoming = Directory('${tmp.path}/临时')..createSync();
    library = Directory('${tmp.path}/视频')..createSync();
    settingsFile = File('${tmp.path}/import_settings.json');
    final settings = ImportSettings(
      incoming: incoming.path,
      library: library.path,
    );
    settingsFile.writeAsStringSync(
      ImportSettings.encodeWithWork(settings, '${tmp.path}/work'),
    );
    tool = (await ImportTool.locate(
      settingsPath: settingsFile.path,
      environment: {
        'EMBYJAV_TEST_SCRAPER': '$repo/backend/tests/fake_scraper.py',
        'EMBYJAV_TEST_RELEASES': '$repo/backend/tests/fake_releases.py',
      },
    ))!;
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  void add(String rel) {
    final f = File('${incoming.path}/$rel')..createSync(recursive: true);
    // 稀疏文件：过 100 MB 门槛又不占空间
    f.openSync(mode: FileMode.write)
      ..truncateSync(150 * 1024 * 1024)
      ..closeSync();
  }

  test('状态 → 预览 → 改番号 → 导入（带进度）→ 撤回', () async {
    add('hhd800.com@ABP-123/hhd800.com@ABP-123.mp4');
    add('abc/random.mp4');

    final st = await tool.status();
    expect((st.pending, st.unrecognized, st.undoable), (1, 1, null));

    final unknown = (await tool.plan()).firstWhere(
      (i) => i.status == 'unrecognized',
    );
    final items = await tool.override(unknown.id, code: 'mkbd-s120');
    expect(items.map((i) => i.code), contains('MKBD-S120'));

    final steps = <String>[];
    final run = await tool.runImport(onProgress: steps.add);
    expect(steps, contains('ABP-123：抓取资料'));
    expect(
      run.results.where((r) => r.status == 'done').map((r) => r.code).toSet(),
      {'ABP-123', 'MKBD-S120'},
    );
    expect(File('${library.path}/ABP-123/movie.nfo').existsSync(), isTrue);

    expect((await tool.status()).undoable, isNotNull);
    expect(await tool.undo(), isEmpty);
    expect(File('${incoming.path}/abc/random.mp4').existsSync(), isTrue);
    expect(
      () => tool.undo(),
      throwsA(
        isA<ImportToolException>().having(
          (e) => e.message,
          'message',
          '没有可以撤回的批次',
        ),
      ),
    );
  });

  test('片库体检 → 移到备份 → 撤回', () async {
    final video = File('${library.path}/ABP-123/ABP-123.mp4')
      ..createSync(recursive: true);
    video.openSync(mode: FileMode.write)
      ..truncateSync(150 * 1024 * 1024)
      ..closeSync();
    File('${library.path}/ABP-123/Thumbs.db').createSync();
    File('${library.path}/OLD-001/movie.nfo').createSync(recursive: true);

    final report = await tool.health();
    expect(report.of('junk').single.path, 'ABP-123/Thumbs.db');
    expect(report.of('orphan').single.isDir, isTrue);
    final junk = report.categories.firstWhere((c) => c.id == 'junk');
    expect((junk.movable, junk.selectedByDefault), (true, true));

    final result = await tool.clean([for (final f in report.findings) f.id]);
    expect(result.moved, hasLength(2));
    expect(File('${library.path}/ABP-123/ABP-123.mp4').existsSync(), isTrue);
    final after = await tool.health();
    expect(after.findings, isEmpty);
    expect(after.undoable, result.batch);

    expect(await tool.undoClean(), isEmpty);
    expect(File('${library.path}/OLD-001/movie.nfo').existsSync(), isTrue);

    // 撤回后这批只剩清单；在备份页删掉
    final list = await tool.backups();
    final batch = list.batches.singleWhere((b) => b.kind == 'cleanup');
    expect((batch.undone, batch.videos), (true, 0));
    expect((await tool.deleteBackup(batch)).batches, isEmpty);
  });

  test('检查新片：演员名有日文，走请求文件；一位出错不影响别人', () async {
    final steps = <String>[];
    final check = await tool.releases([
      {
        'name': '三上悠亜',
        'source_id': '',
        'since': '2026-08-29',
        'codes': ['SSIS-001'],
      },
      {'name': '没这个人', 'source_id': '', 'since': '', 'codes': <String>[]},
    ], onProgress: steps.add);
    expect(steps, ['三上悠亜（1/2）', '没这个人（2/2）']);
    final mikami = check.actors.first;
    expect(mikami.sourceId, 'okq');
    expect(mikami.releases.map((r) => r.code), contains('SONE-999'));
    expect(
      mikami.releases.firstWhere((r) => r.code == 'OFJE-667').compilation,
      isTrue,
    );
    expect(check.actors.last.error, contains('找不到'));
  });

  test('没设置文件夹给中文原因', () async {
    settingsFile.writeAsStringSync(
      jsonEncode(ImportSettings(library: library.path).toJson()),
    );
    expect(
      () => tool.status(),
      throwsA(
        isA<ImportToolException>().having(
          (e) => e.message,
          'message',
          '还没设置下载文件夹',
        ),
      ),
    );
  });

  test('设置的 JSON 和导入工具对得上', () {
    final s = ImportSettings(
      incoming: r'Z:\临时',
      library: r'Z:\视频',
      proxy: 'http://127.0.0.1:7897',
      translateEngine: 'baidu',
      translateAppId: 'id',
      translateKey: 'k',
    );
    expect(s.toJson(work: 'W'), {
      'incoming': r'Z:\临时',
      'library': r'Z:\视频',
      'work': 'W',
      'scraper': {
        // 存成不带协议的写法，导入工具读的时候补 http://
        'proxy': '127.0.0.1:7897',
        'subtitles': true,
        'highres_cover': true,
        'translate': {'engine': 'baidu', 'app_id': 'id', 'api_key': 'k'},
        'sites': <String, dynamic>{},
      },
    });
    expect(ImportSettings.decode(s.encode()).translateKey, 'k');
    expect(ImportSettings().ready, isFalse);
  });

  test('代理不要求写 http://，https:// 也改对', () {
    for (final raw in [
      '127.0.0.1:7897',
      'http://127.0.0.1:7897/',
      'https://127.0.0.1:7897',
      ' HTTPS://127.0.0.1:7897 ',
    ]) {
      expect(normalizeProxy(raw), '127.0.0.1:7897', reason: raw);
    }
    expect(
      normalizeProxy('socks5://127.0.0.1:7891'),
      'socks5://127.0.0.1:7891',
    );
    // 旧版存的 https:// 读出来就是改好的
    final old = ImportSettings.fromJson({
      'scraper': {'proxy': 'https://127.0.0.1:7897'},
    });
    expect(old.proxy, '127.0.0.1:7897');
  });

  test('站点地址：只存改过的，导入工具能列出默认地址', () async {
    final s = ImportSettings(
      sites: {
        'javdb': const SiteSetting(url: 'https://javdb999.com'),
        'javbus': const SiteSetting(enabled: false),
        'jav321': const SiteSetting(),
      },
    );
    expect(s.toJson()['scraper']['sites'], {
      'javdb': {'url': 'https://javdb999.com'},
      'javbus': {'enabled': false},
    });
    expect(ImportSettings.decode(s.encode()).sites['javbus']!.enabled, isFalse);

    // 设置文件没填文件夹时也能列
    settingsFile.writeAsStringSync(jsonEncode(ImportSettings().toJson()));
    final sites = await tool.sites();
    final javdb = sites.firstWhere((x) => x.id == 'javdb');
    expect(javdb.defaultUrl, 'https://javdb.com');
    expect(javdb.groupLabel, contains('普通番号'));
  });
}
