import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';
import 'package:localemby/library/library_repository.dart';
import 'package:localemby/library/tag_map.dart';

/// P3-2：标签整理、演员 / 厂牌统计、系列（Emby 合集）归属。
void main() {
  group('标签整理', () {
    test('繁体转简体、日文和同义词合并', () {
      expect(unifyTag('單體作品'), '单体作品');
      expect(unifyTag('苗條'), '苗条');
      expect(unifyTag('キス・接吻'), '接吻');
      expect(unifyTag('騎乗位'), '骑乘位');
      expect(unifyTag('女上位'), '骑乘位');
      expect(unifyTag('已婚婦女'), '人妻');
      expect(unifyTag('戲劇'), '剧情');
      expect(unifyTag('ＯＬ'), 'OL');
    });

    test('丢掉画质、平台和电影类型', () {
      expect(unifyTag('高畫質'), isNull);
      expect(unifyTag('フルハイビジョン(FHD)'), isNull);
      expect(unifyTag('DMM獨家'), isNull);
      expect(unifyTag('内嵌字幕'), isNull);
      expect(unifyTag('Drama'), isNull);
      expect(unifyTag('紀錄片'), isNull);
      expect(dropReason('Crime'), contains('电影'));
      expect(dropReason('巨乳'), isNull);
    });

    test('JavSP 整串拼起来的日文标签', () {
      expect(unifyTags(['スレンダー,主観,単体作品,巨尻']), ['苗条', '主观视角', '单体作品', '美臀']);
    });

    test('逗号连在一起的拆开，去重保序', () {
      expect(unifyTags(['巨乳,中出', '中出し', '有码', '巨乳']), ['巨乳', '中出']);
    });
  });

  group('浏览', () {
    late HttpServer server;
    late LibraryRepository repo;

    Map<String, dynamic> movie(
      String id,
      String num,
      List<String> actors, {
      String studio = 'S1',
      List<String> tags = const [],
      bool vr = false,
      String added = '2026-01-01T00:00:00Z',
    }) => {
      'Id': id,
      'Name': num,
      'Type': 'Movie',
      'ProviderIds': {'num': num},
      'Path': '/v/$num/$num.mp4',
      'People': [
        for (final a in actors)
          {
            'Name': a,
            'Type': 'Actor',
            'Id': 'p-$a',
            if (a == '甲' && id == '2') 'PrimaryImageTag': 'img',
          },
      ],
      'Studios': [
        {'Name': studio},
      ],
      'TagItems': [
        for (final t in [...tags, if (vr) 'VR']) {'Name': t},
      ],
      'DateCreated': added,
    };

    setUp(() async {
      final items = [
        movie('1', 'ABF-001', ['甲', '乙'], tags: ['苗條']),
        movie(
          '2',
          'ABF-002',
          ['甲'],
          tags: ['苗条', '高畫質'],
          added: '2026-05-01T00:00:00Z',
        ),
        movie('3', 'SSIS-001', ['甲', '乙', '丙'], studio: 'S2'),
        movie('4', 'DSVR-001', ['乙'], studio: 'S2', vr: true),
      ];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final q = request.uri.queryParameters;
        final Object body;
        if (q['IncludeItemTypes'] == 'BoxSet') {
          body = {
            'Items': [
              {'Id': 'bs1', 'Name': '系列 A', 'Type': 'BoxSet'},
              // 电影库的合集：成员不在这个媒体库里，应该被过滤掉
              {'Id': 'bs2', 'Name': '某电影合集', 'Type': 'BoxSet'},
            ],
          };
        } else if (q['ParentId'] == 'bs1') {
          body = {
            'Items': [
              {'Id': '1', 'Name': 'ABF-001', 'Type': 'Movie'},
              {'Id': '3', 'Name': 'SSIS-001', 'Type': 'Movie'},
            ],
          };
        } else if (q['ParentId'] == 'bs2') {
          body = {
            'Items': [
              {'Id': 'm9', 'Name': 'Movie', 'Type': 'Movie'},
            ],
          };
        } else {
          body = {'Items': items, 'TotalRecordCount': items.length};
        }
        request.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(body));
        await request.response.close();
      });
      repo = LibraryRepository(
        EmbyClient(
          server: 'http://127.0.0.1:${server.port}',
          deviceId: 'test',
          userId: 'u1',
          token: 'tk',
        ),
        'lib',
      );
      await repo.load();
    });

    tearDown(() => server.close(force: true));

    test('演员统计：作品数、VR 数、头像取有图的那条、常合作演员', () {
      final stats = repo.actorStats();
      expect(stats.map((a) => a.name), ['甲', '乙', '丙']);
      final yi = repo.actor('乙')!;
      expect(yi.works, 3);
      expect(yi.vr, 1);
      expect(repo.actor('甲')!.person.imageTag, 'img');
      final co = repo.coActors('甲');
      expect(co.map((e) => (e.$1.name, e.$2)), [('乙', 2), ('丙', 1)]);
    });

    test('厂牌：按作品数排，组内新入库在前', () {
      final groups = repo.studioGroups();
      expect(groups.map((g) => g.name), ['S1', 'S2']);
      expect(groups.first.works.map((w) => w.code), ['ABF-002', 'ABF-001']);
    });

    test('标签筛选：开整理后繁简合并、丢掉画质标签', () {
      expect(repo.tagOptions().map((o) => o.$1), containsAll(['苗條', '苗条']));
      repo.useUnifiedTags = true;
      expect(repo.tagOptions(), contains(('苗条', 2)));
      expect(repo.tagOptions().map((o) => o.$1), isNot(contains('高画质')));
      expect(repo.query(const WorkQuery(tag: '苗条')).length, 2);
    });

    test('系列：只留本库有作品的合集，作品能反查所属系列', () async {
      await repo.loadSeries();
      expect(repo.seriesLoaded, isTrue);
      expect(repo.series.map((s) => s.name), ['系列 A']);
      expect(repo.series.first.works.length, 2);
      final abf1 = repo.byItemId('1')!;
      expect(repo.seriesOf(abf1).map((s) => s.name), ['系列 A']);
      expect(repo.seriesOf(repo.byItemId('2')!), isEmpty);
    });
  });
}
