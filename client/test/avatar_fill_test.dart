import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';
import 'package:localemby/emby/models.dart';
import 'package:localemby/library/avatar_fill.dart';
import 'package:localemby/library/gfriends.dart';
import 'package:localemby/library/library_repository.dart';

/// 补演员头像：假 Emby + 假 Gfriends 放在同一个本机服务里，走真的 HTTP。
/// 要真的发请求，不能和 testWidgets 放在一个文件里。
void main() {
  late HttpServer server;
  late Directory dir;
  late AvatarFill fill;
  final uploads = <String, (List<int>, String)>{};
  final deletes = <String>[];
  var treeRequests = 0;
  final image = List<int>.generate(300, (i) => i % 256);

  // Emby 里各位演员头像的样子
  const paths = {
    'p-local': '/config/metadata/People/本地/folder.jpg',
    'p-ext-ok': 'https://ok.example/a.jpg',
    'p-ext-bad': 'https://seejav.example/b.jpg',
  };

  setUp(() async {
    uploads.clear();
    deletes.clear();
    treeRequests = 0;
    dir = await Directory.systemTemp.createTemp('avatar_test');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final path = r.uri.path;
      final res = r.response;
      final body = await utf8.decodeStream(r);
      final m = RegExp(r'^/emby/Items/([^/]+)/Images(/Primary)?(/Delete)?$')
          .firstMatch(path);
      if (path == '/gf/Filetree.json') {
        treeRequests++;
        res.headers.contentType = ContentType.json;
        res.write(
          jsonEncode({
            'Content': {
              'z-厂牌': {'三上悠亜.jpg': '三上悠亜.jpg?t=1'},
              'z-AI-Fix': {'三上悠亜.jpg': '三上悠亜-AI-Fix.jpg?t=2'},
              'y-其他': {'ABC子.jpg': 'ABC子.jpg?t=3', '旧名.jpg': '旧名.jpg?t=4'},
            },
          }),
        );
      } else if (path.startsWith('/gf/Content/')) {
        res.headers.contentType = ContentType('image', 'jpeg');
        res.add(image);
      } else if (m != null && m[2] == null) {
        // 头像存在哪
        res.headers.contentType = ContentType.json;
        final p = paths[m[1]];
        res.write(
          jsonEncode([
            if (p != null) {'ImageType': 'Primary', 'Path': p},
          ]),
        );
      } else if (m != null && r.method == 'GET') {
        res.statusCode = m[1] == 'p-ext-bad' ? 500 : 200;
      } else if (m != null && r.method == 'POST' && m[3] == null) {
        if (m[1] == 'p-new') {
          res.statusCode = 500; // 这一位上传失败
        } else {
          uploads[m[1]!] = (
            base64Decode(body),
            r.headers.contentType!.mimeType,
          );
          res.statusCode = 204;
        }
      } else if (m != null && r.method == 'DELETE') {
        res.statusCode = 405; // 不收 DELETE 的 Emby：要退回 POST …/Delete
      } else if (m != null && m[3] != null) {
        deletes.add(m[1]!);
        res.statusCode = 204;
      } else {
        res.statusCode = 404;
      }
      await res.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    fill = AvatarFill(
      emby: EmbyClient(server: base, deviceId: 't', userId: 'u', token: 'tk'),
      gfriends: Gfriends(cacheDir: dir, base: '$base/gf'),
      backupDir: Directory('${dir.path}/avatar_backup'),
    );
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  ActorStat stat(String id, String name, {String? tag, int works = 1}) =>
      ActorStat(EmbyPerson(id: id, name: name, imageTag: tag))..works = works;

  final actors = [
    stat('p-mikami', '三上悠亜', works: 9),
    stat('p-ext-bad', 'ＡＢＣ　子', tag: 't2', works: 5),
    stat('p-local', '本地', tag: 't3'),
    stat('p-ext-ok', '外链好', tag: 't4'),
    stat('p-new', '新名（旧名）'),
    stat('p-none', '谁也不是'),
  ];

  test('检查：分清四种状态，只补没有头像和外链坏的', () async {
    final survey = await fill.survey(actors);
    expect(survey.count(AvatarState.none), 3);
    expect(survey.count(AvatarState.local), 1);
    expect(survey.count(AvatarState.externalOk), 1);
    expect(survey.count(AvatarState.externalBroken), 1);
    expect(
      [for (final a in survey.fixable) a.id],
      ['p-mikami', 'p-ext-bad', 'p-new'],
    );
    // 同一个人有多份时优先 AI-Fix
    expect(survey.fixable.first.gfriends, contains('AI-Fix'));
    // 一周内第二次用缓存
    await fill.survey(actors);
    expect(treeRequests, 1);
  });

  test('补完能撤回；上传失败的那位撤回时不删', () async {
    final survey = await fill.survey(actors);
    final run = await fill.apply(survey.fixable);
    expect(run.done, unorderedEquals(['三上悠亜', 'ＡＢＣ　子']));
    expect(run.failed, hasLength(1));
    expect(uploads['p-mikami']!.$1, image);
    expect(uploads['p-mikami']!.$2, 'image/jpeg');

    final batch = await fill.latestBatch();
    expect(batch, isNotNull);
    expect(batch!.entries, hasLength(3));
    expect(batch.uploadedCount, 2);

    final undo = await fill.undo(batch);
    expect(undo.done, hasLength(2));
    expect(deletes, unorderedEquals(['p-mikami', 'p-ext-bad']));
    expect(await fill.latestBatch(), isNull);
  });

  test('名字：全角转半角、括号里的旧名也试', () {
    expect(normName('ＡＢＣ　子 '), 'ABC子');
    expect(nameVariants('新名（旧名）'), ['新名(旧名)', '新名', '旧名']);
  });

  test('代理：填了就走代理，http:// 可省略', () {
    final x = Uri.parse('https://raw.githubusercontent.com/x');
    expect(proxyRule('127.0.0.1:7897')(x), 'PROXY 127.0.0.1:7897');
    expect(proxyRule('http://127.0.0.1:7890/')(x), 'PROXY 127.0.0.1:7890');
  });
}
