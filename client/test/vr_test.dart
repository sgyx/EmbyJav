import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/models.dart';
import 'package:localemby/library/work.dart';
import 'package:localemby/player/vr_handoff.dart';
import 'package:localemby/ui/vr_actions.dart';

PlaybackTicket ticket(String id) => PlaybackTicket(
  itemId: id,
  mediaSourceId: 'ms$id',
  playSessionId: 'ps',
  url: 'http://nas:8096/emby/Videos/$id/stream?Static=true&api_key=tk',
  container: 'mp4',
  size: 1,
  videoCodec: 'hevc',
  videoHeight: 4096,
  runTimeTicks: 36000000000,
);

void main() {
  test('直传地址补上扩展名，查询参数不动', () {
    expect(
      ticket('1').urlWithExtension,
      'http://nas:8096/emby/Videos/1/stream.mp4?Static=true&api_key=tk',
    );
  });

  test('单段片：一个视频 JSON，投影写明 180° 左右', () {
    final files = VrHandoff.buildFiles(
      base: 'http://127.0.0.1:5000',
      prefix: '/h1',
      title: 'DSVR-047',
      segments: [ticket('1')],
      thumbnailUrl: 'thumb',
      projection: VrProjection.dome180Sbs,
    );
    expect(files.keys, ['/h1/part1.json']);
    final v = jsonDecode(files['/h1/part1.json']!) as Map;
    expect(v['title'], 'DSVR-047');
    expect(v['screenType'], 'dome');
    expect(v['stereoMode'], 'sbs');
    expect(v['videoLength'], 3600);
    final enc = (v['encodings'] as List).single as Map;
    expect(enc['name'], 'h265');
    expect((enc['videoSources'] as List).single, {
      'resolution': 4096,
      'url': 'http://nas:8096/emby/Videos/1/stream.mp4?Static=true&api_key=tk',
    });
  });

  test('普通片交给 DeoVR：平面、不是 3D', () {
    final files = VrHandoff.buildFiles(
      base: 'http://127.0.0.1:5000',
      prefix: '/h3',
      title: 'ABF-017',
      segments: [ticket('1')],
      thumbnailUrl: 'thumb',
      projection: VrProjection.flat,
    );
    final v = jsonDecode(files['/h3/part1.json']!) as Map;
    expect(
      (v['is3d'], v['screenType'], v['stereoMode']),
      (false, 'flat', 'off'),
    );
  });

  test('多段片：片单指回本机 JSON 服务上的各段', () {
    final files = VrHandoff.buildFiles(
      base: 'http://127.0.0.1:5000',
      prefix: '/h2',
      title: 'DSVR-047',
      segments: [ticket('1'), ticket('2')],
      thumbnailUrl: 'thumb',
      projection: VrProjection.dome180Sbs,
    );
    expect(
      files.keys,
      containsAll(['/h2/part1.json', '/h2/part2.json', '/h2/all.json']),
    );
    final list =
        ((jsonDecode(files['/h2/all.json']!) as Map)['scenes'] as List)
                .single['list']
            as List;
    expect(list.map((e) => e['video_url']), [
      'http://127.0.0.1:5000/h2/part1.json',
      'http://127.0.0.1:5000/h2/part2.json',
    ]);
    expect(list.first['title'], 'DSVR-047 第 1 段');
  });

  test('投影按标签：默认 180° 左右，VR360 / -TB 例外', () {
    Work vr(List<String> tags) => groupWorks([
      EmbyItem.fromJson({
        'Id': '1',
        'Name': 'DSVR-1',
        'Type': 'Movie',
        'ProviderIds': {'num': 'DSVR-1'},
        'TagItems': [
          for (final t in tags) {'Name': t},
        ],
      }),
    ]).single;
    expect(projectionOf(vr([])), VrProjection.dome180Sbs);
    expect(projectionOf(vr(['VR360'])), VrProjection.sphere360Sbs);
    expect(projectionOf(vr(['VR180-TB'])), VrProjection.dome180Tb);
    expect(projectionOf(vr(['VR360_TB'])), VrProjection.sphere360Tb);
    final flat = groupWorks([
      EmbyItem.fromJson({
        'Id': '2',
        'Name': 'ABF-017',
        'Type': 'Movie',
        'ProviderIds': {'num': 'ABF-017'},
      }),
    ]).single;
    expect(projectionOf(flat), VrProjection.flat);
  });
}
