import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/models.dart';
import 'package:localemby/library/work.dart';
import 'package:localemby/ui/vr_actions.dart';

/// 片库规则的共用测试样例（test/fixtures/work_rules.json）。EmbyJav VR（quest_player/）的
/// WorkRulesFixtureTest.kt 跑的是同一份：这边改了规则、那边没跟上，那边的测试就会红。
void main() {
  final fixture =
      jsonDecode(File('test/fixtures/work_rules.json').readAsStringSync())
          as Map<String, dynamic>;

  test('codeKey', () {
    for (final c in fixture['codeKey'] as List) {
      expect(codeKey(c['in'] as String), c['out'], reason: '输入 ${c['in']}');
    }
  });

  test('searchKey', () {
    for (final c in fixture['searchKey'] as List) {
      expect(searchKey(c['in'] as String), c['out'], reason: '输入 ${c['in']}');
    }
  });

  for (final c in fixture['cases'] as List) {
    final name = c['name'] as String;
    test(name, () {
      final items = [
        for (final j in c['items'] as List)
          EmbyItem.fromJson(j as Map<String, dynamic>),
      ];
      final works = groupWorks(items);
      final expected = c['works'] as List;
      expect(
        works.map((w) => w.key).toList(),
        expected.map((e) => e['key']).toList(),
        reason: '合并出的作品',
      );
      for (var i = 0; i < works.length; i++) {
        final w = works[i];
        final e = expected[i] as Map<String, dynamic>;
        final r = '作品 ${w.key}';
        expect(w.code, e['code'], reason: '$r code');
        expect(w.item.id, e['primaryId'], reason: '$r 主版本');
        expect(
          [
            for (final v in w.versions)
              {
                'id': v.item.id,
                'marks': [for (final m in v.marks) m.name],
                'label': v.label,
              },
          ],
          e['versions'],
          reason: '$r 版本',
        );
        expect(w.isMultiPart, e['isMultiPart'], reason: '$r isMultiPart');
        expect(w.isVr, e['isVr'], reason: '$r isVr');
        expect(w.hasChineseSub, e['hasChineseSub'], reason: '$r hasChineseSub');
        expect(w.is4K, e['is4K'], reason: '$r is4K');
        expect(w.watched, e['watched'], reason: '$r watched');
        expect(w.inProgress, e['inProgress'], reason: '$r inProgress');
        expect(
          w.progress,
          closeTo((e['progress'] as num).toDouble(), 1e-9),
          reason: '$r progress',
        );
        expect(projectionOf(w).name, e['projection'], reason: '$r 投影');
        if (e.containsKey('tags')) expect(w.tags, e['tags'], reason: '$r 标签');
      }
      for (final m in c['matches'] as List) {
        final q = m['query'] as String;
        expect(
          [
            for (final w in works)
              if (w.matches(q)) w.key,
          ],
          m['keys'],
          reason: '搜索「$q」',
        );
      }
    });
  }
}
