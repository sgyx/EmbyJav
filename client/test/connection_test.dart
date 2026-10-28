import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';

/// 在家 / 在外面切换地址：连不上时要说人话，换地址时沿用令牌。
/// 这里要真的发网络请求，不能和 testWidgets 放在一个文件里（那会把 HttpClient 换成一律返回 400 的假实现）。
void main() {
  test('连不上时报人话，不带 SocketException 原文', () async {
    // 本机 1 号端口没有服务，会被拒绝连接
    final client = EmbyClient(
      server: '127.0.0.1:1',
      deviceId: 't',
      userId: 'u',
      token: 'tk',
    );
    final error = await client.views().then<Object?>(
      (_) => null,
      onError: (Object e) => e,
    );
    expect(error, isA<EmbyUnreachableException>());
    expect('$error', startsWith('连不上 Emby（127.0.0.1:1）'));
    expect('$error', contains('拒绝连接'));
    expect('$error', isNot(contains('Socket')));
  });

  test('Emby 回的长堆栈只留第一行', () {
    final e = EmbyException(
      500,
      'System.NullReferenceException: boom\n   at Foo.Bar()\n   at Baz()',
    );
    expect('$e', 'Emby 返回错误 500：System.NullReferenceException: boom');
  });

  test('换地址时用原来的令牌验证', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final seen = <String>[];
    server.listen((r) async {
      seen.add('${r.uri.path} ${r.headers.value('X-Emby-Token')}');
      r.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'Id': 'u1', 'Name': 'sgyx'}));
      await r.response.close();
    });
    final client = EmbyClient(
      server: 'http://127.0.0.1:${server.port}/emby/',
      deviceId: 't',
      userId: 'u1',
      token: 'old-token',
    );
    await client.checkSession();
    expect(seen, ['/emby/Users/u1 old-token']);
    await server.close(force: true);
  });
}
