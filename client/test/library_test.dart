import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';
import 'package:localemby/emby/models.dart';
import 'package:localemby/library/library_repository.dart';
import 'package:localemby/library/work.dart';

EmbyItem movie(
  String id,
  String num,
  String path, {
  List<String> actors = const ['演员 A'],
  List<String> tags = const [],
  bool played = false,
  int position = 0,
  String added = '2026-01-01T00:00:00Z',
  String release = '2023-01-01T00:00:00Z',
}) => EmbyItem.fromJson({
  'Id': id,
  'Name': num,
  'Type': 'Movie',
  'ProviderIds': {'num': num},
  'Path': path,
  'People': [
    for (final a in actors) {'Name': a, 'Type': 'Actor', 'Id': 'p-$a'},
  ],
  'TagItems': [
    for (final t in tags) {'Name': t},
  ],
  'DateCreated': added,
  'PremiereDate': release,
  'RunTimeTicks': 72000000000,
  'UserData': {'Played': played, 'PlaybackPositionTicks': position},
});

EmbyItem series(
  String id,
  String num,
  String folder, {
  int total = 3,
  int unplayed = 3,
}) => EmbyItem.fromJson({
  'Id': id,
  'Name': num,
  'Type': 'Series',
  'ProviderIds': {'num': num},
  'Path': '/volume1/sgyx/视频/$folder',
  'People': [
    {'Name': '演员 V', 'Type': 'Actor', 'Id': 'pv'},
  ],
  'RecursiveItemCount': total,
  'UserData': {'UnplayedItemCount': unplayed},
});

void main() {
  test('番号规范化：忽略大小写、下划线和前导零', () {
    expect(codeKey('prdvr-44'), 'PRDVR-44');
    expect(codeKey('PRDVR-044'), 'PRDVR-44');
    expect(codeKey('abf_007'), 'ABF-7');
    expect(codeKey('FC2-PPV-1234567'), 'FC2-PPV-1234567');
    expect(searchKey('ssis001'), 'SSIS1');
    expect(searchKey('SSIS-001'), 'SSIS1');
  });

  test('从文件夹或文件名后缀识别版本', () {
    String label(String num, String path) =>
        WorkVersion(movie('x', num, path), num).label;
    expect(label('ABF-007', '/v/ABF-007-C/ABF-007-C.mp4'), '中文字幕');
    expect(label('CAWD-186', '/v/cawd-186-4K/cawd-186-4K.mp4'), '4K');
    expect(label('ABF-029', '/v/ABF-029/ABF-029.mp4'), '原版');
    expect(label('MIDA-278', '/v/MIDA-278/hhd800.com@MIDA-278.mp4'), '原版');
    expect(label('SSIS-001', '/v/SSIS-001-UC/SSIS-001-UC.mp4'), '无码');
    // 番号里本身带 C 的不能误判（ABC-123）
    expect(label('ABC-123', '/v/ABC-123/ABC-123.mp4'), '原版');
    // 文件夹名少了前导零也能定位番号
    expect(
      WorkVersion(series('s', 'PRDVR-044', 'PRDVR-44'), 'PRDVR-044').label,
      '原版',
    );
  });

  test('同番号的多个版本合并成一部作品，主版本优先中文字幕', () {
    final works = groupWorks([
      movie('1', 'ABF-007', '/v/ABF-007/ABF-007.mp4'),
      movie('2', 'ABF-007', '/v/ABF-007-C/ABF-007-C.mp4'),
      movie('3', 'ABF-029', '/v/ABF-029/ABF-029.mp4'),
    ]);
    expect(works.length, 2);
    final abf7 = works.firstWhere((w) => w.key == 'ABF-7');
    expect(abf7.versions.length, 2);
    expect(abf7.primary.label, '中文字幕');
    expect(abf7.hasChineseSub, isTrue);
  });

  test('VR、多段、看过、看到一半的判断', () {
    final works = groupWorks([
      series('s1', 'DSVR-047', 'dsvr-047', total: 2, unplayed: 2),
      series('s2', 'OFJE-252', 'OFJE-252', total: 3, unplayed: 1),
      movie('m1', 'ABF-034', '/v/ABF-034/ABF-034.mp4', played: true),
      movie('m2', 'ABF-043', '/v/abf-043/abf-043.mp4', position: 36000000000),
    ]);
    Work w(String key) => works.firstWhere((x) => x.key == key);
    expect(w('DSVR-47').isVr, isTrue);
    expect(w('DSVR-47').isMultiPart, isTrue);
    expect(w('OFJE-252').isVr, isFalse);
    expect(w('OFJE-252').inProgress, isTrue);
    expect(w('OFJE-252').progress, closeTo(2 / 3, 0.001));
    expect(w('ABF-34').watched, isTrue);
    expect(w('ABF-43').inProgress, isTrue);
    expect(w('ABF-43').progress, closeTo(0.5, 0.001));
  });

  test('筛选、排序和搜索', () {
    // 筛选不访问网络，客户端只是占位
    final repo =
        LibraryRepository(
            EmbyClient(server: 'http://127.0.0.1:1', deviceId: 't'),
            'lib',
          )
          ..works = groupWorks([
            movie(
              '1',
              'ABF-007',
              '/v/ABF-007-C/ABF-007-C.mp4',
              added: '2026-03-01T00:00:00Z',
            ),
            movie(
              '2',
              'SSIS-001',
              '/v/SSIS-001/SSIS-001.mp4',
              actors: ['演员 B'],
              added: '2026-02-01T00:00:00Z',
            ),
            movie(
              '3',
              'CAWD-186',
              '/v/cawd-186-4K/cawd-186-4K.mp4',
              tags: ['4K'],
              added: '2026-01-01T00:00:00Z',
            ),
          ]);
    List<String> codes(WorkQuery q) =>
        repo.query(q).map((w) => w.code).toList();

    expect(codes(const WorkQuery()), ['ABF-007', 'SSIS-001', 'CAWD-186']);
    expect(codes(const WorkQuery(descending: false)), [
      'CAWD-186',
      'SSIS-001',
      'ABF-007',
    ]);
    expect(codes(const WorkQuery(flags: {WorkFlag.chineseSub})), ['ABF-007']);
    expect(codes(const WorkQuery(flags: {WorkFlag.fourK})), ['CAWD-186']);
    expect(codes(const WorkQuery(actor: '演员 B')), ['SSIS-001']);
    expect(codes(const WorkQuery(text: 'ssis1')), ['SSIS-001']);
    expect(codes(const WorkQuery(text: 'abf007')), ['ABF-007']);
    expect(codes(const WorkQuery(text: '演员 B')), ['SSIS-001']);
  });
}
