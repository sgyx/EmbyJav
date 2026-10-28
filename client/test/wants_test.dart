import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';
import 'package:localemby/library/wants.dart';

/// 想要清单的规则（不联网）和存进 Emby 的读写（假 Emby，走真的 HTTP；所以不和 testWidgets 放一个文件）。
void main() {
  final now = DateTime(2026, 10, 28, 20);

  group('规则', () {
    test('订阅起点是两个月前；早于起点、合集、库里有的、清单里有的都不加', () {
      final d = WantsData();
      WantsRules.subscribe(d, '三上悠亜', now: now);
      expect(d.sub('三上悠亜')!.since, '2026-08-29');
      // 已经「不要了」的不再加回来
      WantsRules.addManual(d, code: 'SONE-998', now: now);
      d.byCode('SONE-998')!.status = WantStatus.dismissed;

      final added = WantsRules.mergeReleases(
        d,
        '三上悠亜',
        [
          Release(code: 'SONE-999', date: '2026-10-20', title: '新作'),
          Release(code: 'SONE-998', date: '2026-10-19'),
          Release(code: 'OFJE-667', date: '2026-10-09', compilation: true),
          Release(code: 'SSIS-001', date: '2026-10-01'),
          Release(code: 'SSIS-500', date: '2022-01-01'),
          Release(code: 'SONE-1000'), // 不知道日期的也加
        ],
        {'SSIS-1'},
        now: now,
      );
      expect(added, 2);
      expect(d.withStatus(WantStatus.want).map((i) => i.code).toSet(), {
        'SONE-999',
        'SONE-1000',
      });
      final item = d.byCode('sone-999')!;
      expect((item.source, item.seen), ('三上悠亜', false));
      expect(item.actors, ['三上悠亜']);
      expect(d.unseen, 2);
    });

    test('对账：库里有了标为已入库，三个月前入库的清掉', () {
      final d = WantsData(
        items: [
          WantItem(code: 'ABP-123', added: now),
          WantItem(code: 'ABP-124', added: now),
          WantItem(
            code: 'OLD-001',
            added: now,
            status: WantStatus.have,
            changed: now.subtract(const Duration(days: 100)),
          ),
        ],
      );
      expect(WantsRules.reconcile(d, {'ABP-123'}, now: now), 1);
      expect(d.byCode('ABP-123')!.status, WantStatus.have);
      expect(d.byCode('ABP-124')!.status, WantStatus.want);
      expect(d.byCode('OLD-001'), isNull);
    });

    test('手动加：番号大写；已有的放回想要；存取后不变', () {
      final d = WantsData();
      WantsRules.addManual(d, code: ' ssis-001 ', now: now);
      d.byCode('SSIS-001')!.status = WantStatus.dismissed;
      WantsRules.addManual(d, code: 'SSIS-1', now: now);
      expect(d.items.single.code, 'SSIS-001');
      expect(d.items.single.status, WantStatus.want);
      WantsRules.subscribe(d, 'x', now: now);
      final back = WantsData.fromJson(
        jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>,
      );
      expect(jsonEncode(back.toJson()), jsonEncode(d.toJson()));
    });
  });

  group('存在 Emby 里', () {
    late HttpServer server;
    late Map<String, dynamic> stored;
    final seen = <String>[];

    setUp(() async {
      seen.clear();
      // Emby 返回的对象里还有别的字段，写回时要原样带着
      stored = {
        'Id': 'embyjav-wants',
        'SortBy': 'SortName',
        'CustomPrefs': <String, dynamic>{},
      };
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        seen.add(
          '${r.method} ${r.uri.path} ${r.uri.queryParameters['Client']} ${r.uri.queryParameters['UserId']}',
        );
        if (r.method == 'POST') {
          stored =
              jsonDecode(await utf8.decodeStream(r)) as Map<String, dynamic>;
          r.response.statusCode = 204;
        } else {
          r.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(stored));
        }
        await r.response.close();
      });
    });

    tearDown(() => server.close(force: true));

    test('读、改、写回；带着 Emby 原来的字段；用自己的 Client 名', () async {
      final store = WantsStore(
        EmbyClient(
          server: 'http://127.0.0.1:${server.port}',
          deviceId: 't',
          userId: 'u1',
          token: 'tk',
        ),
      );
      expect((await store.load()).items, isEmpty);
      await store.update((d) {
        WantsRules.addManual(d, code: 'SSIS-001');
        WantsRules.subscribe(d, '三上悠亜');
        return true;
      });
      expect(stored['SortBy'], 'SortName');
      expect(stored['Client'], 'embyjav');
      final again = await store.load();
      expect(again.items.single.code, 'SSIS-001');
      expect(again.subs.single.name, '三上悠亜');
      expect(store.data.value!.subs, hasLength(1));
      expect(
        seen.first,
        'GET /emby/DisplayPreferences/embyjav-wants embyjav u1',
      );
      // 没改动就不写
      final posts = seen.where((s) => s.startsWith('POST')).length;
      await store.update((_) => false);
      expect(seen.where((s) => s.startsWith('POST')).length, posts);
    });
  });
}
