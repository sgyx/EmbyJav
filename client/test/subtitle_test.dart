import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';

/// 用本机假服务器模拟 Emby 的 PlaybackInfo，检查外挂字幕的识别和地址拼接。
void main() {
  late HttpServer server;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = {
        'PlaySessionId': 'ps1',
        'MediaSources': [
          {
            'Id': 'ms1',
            'Container': 'mp4',
            'Size': 1024,
            'MediaStreams': [
              {'Type': 'Video', 'Index': 0, 'Codec': 'h264'},
              {'Type': 'Audio', 'Index': 1, 'Codec': 'aac'},
              // 视频里内嵌的字幕：播放器自己识别，不算外挂
              {
                'Type': 'Subtitle',
                'Index': 2,
                'Codec': 'subrip',
                'IsExternal': false,
                'IsTextSubtitleStream': true,
              },
              // 同名 .srt，没有语言标记
              {
                'Type': 'Subtitle',
                'Index': 3,
                'Codec': 'subrip',
                'IsExternal': true,
                'IsTextSubtitleStream': true,
                'DisplayTitle': 'Und (SUBRIP)',
              },
              // 中文 ass
              {
                'Type': 'Subtitle',
                'Index': 4,
                'Codec': 'ass',
                'IsExternal': true,
                'IsTextSubtitleStream': true,
                'Language': 'chi',
                'DisplayTitle': '中文 (ASS)',
              },
              // 图形字幕：直传播放用不了，跳过
              {
                'Type': 'Subtitle',
                'Index': 5,
                'Codec': 'pgssub',
                'IsExternal': true,
                'IsTextSubtitleStream': false,
              },
            ],
          },
        ],
      };
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await request.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  test('只把外挂的文本字幕列出来，并拼出 Emby 字幕地址', () async {
    final client = EmbyClient(
      server: 'http://127.0.0.1:${server.port}',
      deviceId: 'test',
      userId: 'u1',
      token: 'tk',
    );
    final ticket = await client.playbackInfo('item1');
    final subs = ticket.externalSubtitles;

    expect(subs.map((s) => s.index), [3, 4]);
    expect(
      subs[0].url,
      contains('/emby/Videos/item1/ms1/Subtitles/3/Stream.srt'),
    );
    expect(subs[0].url, contains('api_key=tk'));
    expect(subs[1].url, contains('/Subtitles/4/Stream.ass'));
    expect(subs[0].isChinese, isFalse);
    expect(subs[1].isChinese, isTrue);
  });
}
