import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/image_cache.dart';

/// 图片缓存：键不含服务器地址，内网和 Tailscale 两个地址共用一份。
/// 要真的发网络请求，不能和 testWidgets 放一个文件。
void main() {
  test('同一张图换地址键相同；换了图（tag 变）键不同', () {
    const path =
        '/emby/Items/123/Images/Primary?maxWidth=360&tag=abc&quality=90';
    final lan = EmbyImageCache.keyFor('http://192.168.1.10:8096$path');
    final ts = EmbyImageCache.keyFor('http://100.64.0.1:8096$path');
    expect(lan, isNotNull);
    expect(lan, ts);
    expect(
      EmbyImageCache.keyFor(
        'http://100.64.0.1:8096/emby/Items/123/Images/Primary?maxWidth=360&tag=xyz',
      ),
      isNot(lan),
    );
    // 横版封面带序号，和竖版封面区分开
    expect(
      EmbyImageCache.keyFor(
        'http://h/emby/Items/123/Images/Backdrop/0?maxWidth=640&tag=abc',
      ),
      '123_Backdrop0_abc_w640',
    );
    // 没有 tag 判断不了图换没换，不缓存
    expect(
      EmbyImageCache.keyFor(
        'http://h/emby/Items/123/Images/Primary?maxWidth=360',
      ),
      isNull,
    );
    expect(EmbyImageCache.keyFor('http://h/other.jpg'), isNull);
  });

  group('读写', () {
    late HttpServer server;
    late Directory dir;
    var hits = 0;
    var status = 200;

    setUp(() async {
      hits = 0;
      status = 200;
      dir = await Directory.systemTemp.createTemp('img_cache_test');
      EmbyImageCache.instance.directoryOverride = dir;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        hits++;
        r.response.statusCode = status;
        if (status == 200) r.response.add([1, 2, 3, 4]);
        await r.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
      EmbyImageCache.instance.directoryOverride = null;
    });

    test('第一次下载并落盘，换个地址再取直接读磁盘', () async {
      const path = '/emby/Items/7/Images/Primary?maxWidth=360&tag=t1';
      final home = 'http://127.0.0.1:${server.port}$path';
      final away = 'http://localhost:${server.port}$path';
      final key = EmbyImageCache.keyFor(home)!;
      expect(await EmbyImageCache.instance.load(home, key), [1, 2, 3, 4]);
      expect(
        await EmbyImageCache.instance.load(away, EmbyImageCache.keyFor(away)!),
        [1, 2, 3, 4],
      );
      expect(hits, 1);
      expect(await EmbyImageCache.instance.size(), 4);
    });

    test('取不到的图记一天，期间不再请求；连不上的不记', () async {
      status = 500;
      final url =
          'http://127.0.0.1:${server.port}/emby/Items/8/Images/Primary?maxWidth=240&tag=t1';
      final key = EmbyImageCache.keyFor(url)!;
      await expectLater(
        EmbyImageCache.instance.load(url, key),
        throwsA(isA<HttpException>()),
      );
      await expectLater(
        EmbyImageCache.instance.load(url, key),
        throwsA(isA<HttpException>()),
      );
      expect(hits, 1);
      // 记录没了（设置里清除缓存）就重新请求；补了头像也会因为 tag 变了而重新请求
      File('${dir.path}/$key.failed').deleteSync();
      status = 200;
      expect(await EmbyImageCache.instance.load(url, key), [1, 2, 3, 4]);
      expect(hits, 2);

      const offline =
          'http://127.0.0.1:1/emby/Items/9/Images/Primary?maxWidth=240&tag=t1';
      await expectLater(
        EmbyImageCache.instance.load(offline, EmbyImageCache.keyFor(offline)!),
        throwsA(anything),
      );
      expect(
        File('${dir.path}/${EmbyImageCache.keyFor(offline)}.failed')
            .existsSync(),
        isFalse,
      );
    });
  });
}
